-- R・Python の切り出しスクリプトに渡す見本。結果を返す SELECT 1 文で書く。
SELECT visit_id, visit_date, ward, age, score
FROM dbo.example_visits
WHERE visit_date >= '2026-04-02'
ORDER BY ward, visit_date, visit_id;
