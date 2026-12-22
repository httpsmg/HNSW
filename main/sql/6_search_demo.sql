DROP INDEX IF EXISTS items_ann_idx;
DROP INDEX IF EXISTS items_demo_idx;

CREATE INDEX items_demo_idx ON items USING hnsw (emb vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);
	
SET hnsw.ef_search = 100;

SELECT id, cid, emb <=> (SELECT emb FROM items WHERE id = 42) AS cos_dist
FROM items
WHERE id <> 42
ORDER BY emb <=> (SELECT emb FROM items WHERE id = 42)
LIMIT 5;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id FROM items
ORDER BY emb <=> (SELECT emb FROM items WHERE id = 42)
LIMIT 10;

SELECT count(*) AS rows_without_iterative_scan
FROM (SELECT id FROM items WHERE cid = 7
	ORDER BY emb <=> (SELECT emb FROM items WHERE id = 42) LIMIT 10) s;
	
SET hnsw.iterative_scan = relaxed_order;
SELECT count(*) AS rows_with_iterative_scan
FROM (SELECT id FROM items WHERE cid = 7
	ORDER BY emb <=> (SELECT emb FROM items WHERE id = 42) LIMIT 10) s;
RESET hnsw.iterative_scan;

DROP INDEX IF EXISTS items_demo_idx;
RESET hnsw.ef_search;