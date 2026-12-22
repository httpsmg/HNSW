SELECT metric, param AS ef_search,
	round(recall::numeric, 4) AS recall_at_10,
    round(p50_ms::numeric, 3) AS p50_ms,
    round(p95_ms::numeric, 3) AS p95_ms,
    round(qps::numeric, 0) AS qps
FROM results
WHERE exp = 'A_metric' AND cfg <> 'exact'
ORDER BY metric, param;

SELECT DISTINCT ON (exp, metric, cfg)
	exp, metric, cfg, param AS best_param,
    round(recall::numeric, 4) AS recall,
    round(p50_ms::numeric, 3) AS p50_ms
FROM results
WHERE recall >= 0.95 AND cfg <> 'exact'
ORDER BY exp, metric, cfg, p50_ms;

SELECT DISTINCT ON (exp, metric, cfg)
	exp, metric, cfg, param AS best_param,
    round(recall::numeric, 4) AS recall,
    round(p50_ms::numeric, 3) AS p50_ms
FROM results
WHERE recall >= 0.99 AND cfg <> 'exact'
ORDER BY exp, metric, cfg, p50_ms;

SELECT r.metric, r.cfg, r.param,
	round(r.recall::numeric, 4) AS recall,
    round(r.p50_ms::numeric, 3) AS p50_ms,
    round(e.p50_ms::numeric, 3) AS exact_p50_ms,
    round((e.p50_ms / r.p50_ms)::numeric, 1) AS speedup
FROM results r
JOIN results e ON e.exp = 'A_metric' AND e.metric = r.metric AND e.cfg = 'exact'
WHERE r.exp = 'A_metric' AND r.cfg <> 'exact' AND r.recall >= 0.95
ORDER BY r.metric, r.p50_ms;

SELECT exp, metric, cfg,
	round(build_s::numeric, 1) AS build_seconds,
    round(size_mb::numeric, 1) AS index_mb
FROM index_log ORDER BY exp, metric, cfg;

SELECT pg_size_pretty(pg_table_size('items')) AS table_size,
	(SELECT count(*) FROM items) AS n_items;
