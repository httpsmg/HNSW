SELECT setseed(0.42);

TRUNCATE centers, items, queries;

INSERT INTO centers
SELECT cid, ARRAY(SELECT rnorm() FROM generate_series(1, 128))::real[]
FROM generate_series(1, 100) AS cid;

INSERT INTO items (id, cid, emb)
SELECT g, c, gen_vec(c)
FROM (SELECT g, 1 + floor(random() * 100)::int AS c
	FROM generate_series(1, 100000) AS g) s;

INSERT INTO queries (qid, emb)
SELECT g, gen_vec(c)
FROM (SELECT g, 1 + floor(random() * 100)::int AS c
	FROM generate_series(1, 1000) AS g) s;

ANALYZE items;
ANALYZE queries;

SELECT (SELECT count(*) FROM items) AS n_items,
	(SELECT count(*) FROM queries) AS n_queries,
	vector_dims(emb) AS dim,
	pg_size_pretty(pg_total_relation_size('items')) AS items_size
FROM items LIMIT 1;
