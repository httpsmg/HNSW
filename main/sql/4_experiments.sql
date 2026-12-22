SET maintenance_work_mem = '1GB';
SET max_parallel_maintenance_workers = 4;
SET max_parallel_workers_per_gather = 0;
SET jit = off;

CREATE OR REPLACE PROCEDURE run_experiments(p_nq int DEFAULT 1000, p_exact_nq int DEFAULT 200)
LANGUAGE plpgsql AS $$
DECLARE
    mtr text;
    ef int;
    pr int;
    i int;
    m_arr int[] := ARRAY[8, 16, 32, 32];
    c_arr int[] := ARRAY[64, 200, 64, 200];
    lists int;
BEGIN
    TRUNCATE bench_raw, index_log;
    COMMIT;

    FOREACH mtr IN ARRAY ARRAY['l2', 'cosine', 'ip', 'l1'] LOOP
        EXECUTE 'DROP INDEX IF EXISTS items_ann_idx';
        PERFORM bench('A_metric', mtr, 'exact', 'exact', 0, 10, 30, p_exact_nq);
		
        CALL make_hnsw('A_metric', mtr, 16, 64);
        FOREACH ef IN ARRAY ARRAY[10, 20, 40, 80, 160, 320] LOOP
            PERFORM bench('A_metric', mtr, 'hnsw_m16_efc64', 'hnsw', ef, 10, 30, p_nq);
        END LOOP;
        COMMIT;
        RAISE NOTICE 'A_metric / % готово', mtr;
    END LOOP;


    FOR i IN 1 .. array_length(m_arr, 1) LOOP
        CALL make_hnsw('B_params', 'l2', m_arr[i], c_arr[i]);
        FOREACH ef IN ARRAY ARRAY[10, 20, 40, 80, 160, 320] LOOP
            PERFORM bench('B_params', 'l2', format('hnsw_m%s_efc%s', m_arr[i], c_arr[i]), 'hnsw', ef, 10, 30, p_nq);
        END LOOP;
        COMMIT;
        RAISE NOTICE 'B_params m=% efc=% готово', m_arr[i], c_arr[i];
    END LOOP;


    lists := round(sqrt((SELECT count(*) FROM items)))::int;
    CALL make_ivfflat('C_ivf', 'l2', lists);
    FOREACH pr IN ARRAY ARRAY[1, 2, 5, 10, 20, 40, 80] LOOP
        PERFORM bench('C_ivf', 'l2', format('ivfflat_l%s', lists), 'ivfflat', pr, 10, 30, p_nq);
    END LOOP;
    COMMIT;

    EXECUTE 'DROP INDEX IF EXISTS items_ann_idx';
    COMMIT;
END
$$;

CALL run_experiments(1000, 200);

SELECT exp, metric, cfg, param,
	round(recall::numeric, 4) AS recall,
	round(p50_ms::numeric, 3) AS p50_ms,
	round(p95_ms::numeric, 3) AS p95_ms,
	round(qps::numeric, 0) AS qps
FROM results ORDER BY exp, metric, cfg, param;
