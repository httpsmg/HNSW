CREATE EXTENSION IF NOT EXISTS vector;

SELECT extversion AS pgvector_version FROM pg_extension WHERE extname = 'vector';

DROP TABLE IF EXISTS bench_raw, index_log, gt, queries, items, centers CASCADE;

CREATE TABLE centers (
    cid int PRIMARY KEY,
    c real[] NOT NULL
);

CREATE TABLE items (
    id int PRIMARY KEY,
    cid int NOT NULL,
    emb vector(128) NOT NULL
);

CREATE TABLE queries (
    qid int PRIMARY KEY,
    emb vector(128) NOT NULL
);

CREATE TABLE gt (
    metric text NOT NULL,
    qid int NOT NULL,
    rnk int NOT NULL,
    id int NOT NULL,
    PRIMARY KEY (metric, qid, rnk)
);

CREATE TABLE index_log (
    exp text,
    metric text,
    method text,
    cfg text,
    build_s float8,
    size_mb float8
);

CREATE TABLE bench_raw (
    exp text,
    metric text,
    cfg text,
    param int,
    qid int,
    ms float8,
    recall float8
);

CREATE VIEW results AS
SELECT exp, metric, cfg, param,
	count(*) AS nq,
	avg(recall) AS recall,
	avg(ms) AS mean_ms,
	percentile_cont(0.5) WITHIN GROUP (ORDER BY ms) AS p50_ms,
	percentile_cont(0.95) WITHIN GROUP (ORDER BY ms) AS p95_ms,
	1000.0 / avg(ms) AS qps
FROM bench_raw
GROUP BY exp, metric, cfg, param;


CREATE OR REPLACE FUNCTION metric_op(p text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
	SELECT CASE p
		WHEN 'l2' THEN '<->'
		WHEN 'cosine' THEN '<=>'
		WHEN 'ip' THEN '<#>'
		WHEN 'l1' THEN '<+>'
	END
$$;

CREATE OR REPLACE FUNCTION metric_opclass(p text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
	SELECT CASE p
		WHEN 'l2' THEN 'vector_l2_ops'
		WHEN 'cosine' THEN 'vector_cosine_ops'
		WHEN 'ip' THEN 'vector_ip_ops'
		WHEN 'l1' THEN 'vector_l1_ops'
	END
$$;


CREATE OR REPLACE FUNCTION rnorm() RETURNS float8
LANGUAGE sql VOLATILE AS $$
	SELECT sqrt(-2.0 * ln(1.0 - random())) * cos(2.0 * pi() * random())
$$;

CREATE OR REPLACE FUNCTION gen_vec(p_cid int) RETURNS vector
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
    v_center real[];
    sc float8 := exp(0.3 * rnorm());
BEGIN
    SELECT c INTO v_center FROM centers WHERE cid = p_cid;
    RETURN (ARRAY(
        SELECT (v_center[i] + 0.7 * rnorm()) * sc
        FROM generate_series(1, 128) AS g(i)
    ))::real[]::vector(128);
END
$$;


CREATE OR REPLACE FUNCTION build_gt(p_metric text, p_kmax int DEFAULT 100)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    q record;
    op text := metric_op(p_metric);
BEGIN
	PERFORM set_config('enable_indexscan', 'off', true);
    PERFORM set_config('enable_bitmapscan', 'off', true);
    PERFORM set_config('enable_seqscan', 'on', true);
    DELETE FROM gt WHERE metric = p_metric;
    FOR q IN SELECT qid, emb FROM queries ORDER BY qid LOOP
		EXECUTE format(
            'INSERT INTO gt(metric, qid, rnk, id) '
            'SELECT %L, %s, (row_number() OVER (ORDER BY d, id))::int, id '
            'FROM (SELECT id, emb %s $1 AS d FROM items ORDER BY d, id LIMIT %s) s',
            p_metric, q.qid, op, p_kmax)
        USING q.emb;
    END LOOP;
END
$$;


CREATE OR REPLACE FUNCTION bench(
	p_exp text, p_metric text, p_cfg text, p_mode text, p_param int,
    p_k int DEFAULT 10, p_warm int DEFAULT 30, p_nq int DEFAULT 1000)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    q record;
    ids int[];
    gt_ids int[];
    t0 timestamptz;
    ms float8;
    rec float8;
    sql text := format(
		'SELECT array_agg(id) FROM (SELECT id FROM items ORDER BY emb %s $1 LIMIT %s) s',
        metric_op(p_metric), p_k);
BEGIN
    PERFORM set_config('enable_seqscan', CASE WHEN p_mode = 'exact' THEN 'on' ELSE 'off' END, true);
    PERFORM set_config('enable_indexscan', CASE WHEN p_mode = 'exact' THEN 'off' ELSE 'on' END, true);
    PERFORM set_config('enable_bitmapscan', 'off', true);
	
    IF p_mode = 'hnsw' THEN
        PERFORM set_config('hnsw.ef_search', p_param::text, true);
    ELSIF p_mode = 'ivfflat' THEN
        PERFORM set_config('ivfflat.probes', p_param::text, true);
    END IF;

    FOR q IN SELECT qid, emb FROM queries WHERE qid <= p_warm ORDER BY qid LOOP
        EXECUTE sql INTO ids USING q.emb;
    END LOOP;


    FOR q IN SELECT qid, emb FROM queries WHERE qid <= p_nq ORDER BY qid LOOP
        t0 := clock_timestamp();
        EXECUTE sql INTO ids USING q.emb;
        ms := extract(epoch FROM clock_timestamp() - t0) * 1000.0;

        SELECT array_agg(id) INTO gt_ids
        FROM gt WHERE metric = p_metric AND qid = q.qid AND rnk <= p_k;

        rec := coalesce(cardinality(ARRAY(
        	SELECT unnest(ids) INTERSECT SELECT unnest(gt_ids))), 0)::float8 / p_k;

        INSERT INTO bench_raw VALUES (p_exp, p_metric, p_cfg, p_param, q.qid, ms, rec);
    END LOOP;
END
$$;

CREATE OR REPLACE PROCEDURE make_hnsw(p_exp text, p_metric text, p_m int, p_efc int)
LANGUAGE plpgsql AS $$
DECLARE t0 timestamptz;
BEGIN
    EXECUTE 'DROP INDEX IF EXISTS items_ann_idx';
    t0 := clock_timestamp();
    EXECUTE format(
        'CREATE INDEX items_ann_idx ON items USING hnsw (emb %s) WITH (m = %s, ef_construction = %s)',
        metric_opclass(p_metric), p_m, p_efc);
    INSERT INTO index_log VALUES (
        p_exp, p_metric, 'hnsw', format('hnsw_m%s_efc%s', p_m, p_efc),
        extract(epoch FROM clock_timestamp() - t0),
        pg_relation_size('items_ann_idx') / 1048576.0);
END
$$;

CREATE OR REPLACE PROCEDURE make_ivfflat(p_exp text, p_metric text, p_lists int)
LANGUAGE plpgsql AS $$
DECLARE t0 timestamptz;
BEGIN
    EXECUTE 'DROP INDEX IF EXISTS items_ann_idx';
    t0 := clock_timestamp();
    EXECUTE format(
        'CREATE INDEX items_ann_idx ON items USING ivfflat (emb %s) WITH (lists = %s)',
        metric_opclass(p_metric), p_lists);
    INSERT INTO index_log VALUES (
        p_exp, p_metric, 'ivfflat', format('ivfflat_l%s', p_lists),
        extract(epoch FROM clock_timestamp() - t0),
        pg_relation_size('items_ann_idx') / 1048576.0);
END
$$;
