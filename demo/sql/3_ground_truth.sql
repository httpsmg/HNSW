DROP INDEX IF EXISTS items_ann_idx;

SELECT build_gt('l2');
SELECT build_gt('cosine');
SELECT build_gt('ip');
SELECT build_gt('l1');

SELECT metric, count(*) AS rows, count(DISTINCT qid) AS queries
FROM gt GROUP BY metric ORDER BY metric;
