WITH RECURSIVE
    params AS (
        SELECT
                    CURRENT_DATE::date AS end_date,
            (CURRENT_DATE - 100)::date AS start_date
    ),

    calendar(dt) AS (
        SELECT start_date FROM params
        UNION ALL
        SELECT (c.dt + INTERVAL '1 day')::date
        FROM calendar c CROSS JOIN params p
        WHERE c.dt < p.end_date
    ),

    purchaser AS (
        SELECT
            purchased_at::date AS dt,
            user_id,
            SUM(usd_price) AS revenue
        FROM fact.can_purchase
        WHERE purchased_at >= (SELECT start_date - 89 FROM params)
          AND purchased_at < (SELECT end_date + 1 FROM params)
          AND user_id NOT IN (SELECT user_id FROM test_user_records)
            and user_id != 14364447
        GROUP BY 1,2
    ),

    cb AS (
        SELECT
            dt,user_id,closing_balance
        FROM fact.user_balance
        WHERE dt >= (SELECT start_date - 90 FROM params)
          AND dt <= (SELECT end_date FROM params)
    ),

    frame_user AS (
        SELECT
            c.dt AS report_dt,
            p.user_id,
            SUM(p.revenue) AS revenue_90d
        FROM calendar c JOIN purchaser p
                             ON p.dt BETWEEN (c.dt - 89) AND c.dt
        GROUP BY 1,2
    ),

    frame_user_bucket AS (
        SELECT
            report_dt,
            user_id,
            revenue_90d,
            CASE
                WHEN revenue_90d < 150 THEN '01. <150'
                WHEN revenue_90d < 1000 THEN '02. <1k'
                WHEN revenue_90d < 2500 THEN '03. <2.5k'
                WHEN revenue_90d < 10000 THEN '04. <10k'
                ELSE '05. >=10k'
                END AS revenue_bucket
        FROM frame_user
    ),

    frame_user_balance AS (
        SELECT
            f.report_dt,
            f.user_id,
            f.revenue_90d,
            f.revenue_bucket,
            cb.closing_balance,
            cb.dt AS balance_dt
        FROM frame_user_bucket f
                 LEFT JOIN cb
                           ON cb.user_id = f.user_id
                               AND cb.dt <= f.report_dt
    QUALIFY ROW_NUMBER() OVER (
    PARTITION BY f.report_dt,f.user_id
    ORDER BY cb.dt DESC
    ) = 1
    ),

    added_user AS (
SELECT
    curr.report_dt,
    curr.user_id,
    curr.revenue_90d,
    curr.revenue_bucket,
    curr.closing_balance
FROM frame_user_balance curr
    LEFT JOIN frame_user_balance prev
ON prev.report_dt = curr.report_dt - 1
    AND prev.user_id = curr.user_id
WHERE prev.user_id IS NULL
    ),

    removed_user AS (
SELECT
    prev.report_dt + 1 AS report_dt,
    prev.user_id,
    prev.revenue_90d,
    prev.revenue_bucket,
    prev.closing_balance
FROM frame_user_balance prev
    LEFT JOIN frame_user_balance curr
ON curr.report_dt = prev.report_dt + 1
    AND curr.user_id = prev.user_id
WHERE curr.user_id IS NULL
    ),

    daily_frame AS (
SELECT
    report_dt,
    revenue_bucket,
    COUNT(*) AS purchaser_count,
    SUM(revenue_90d) AS revenue_90d,
    SUM(closing_balance) AS purchaser_balance
FROM frame_user_balance
GROUP BY 1,2
    ),

    daily_added AS (
SELECT
    report_dt,
    revenue_bucket,
    COUNT(*) AS added_user_count,
    SUM(revenue_90d) AS added_revenue_90d,
    SUM(closing_balance) AS added_balance
FROM added_user
GROUP BY 1,2
    ),

    daily_removed AS (
SELECT
    report_dt,
    revenue_bucket,
    COUNT(*) AS removed_user_count,
    SUM(revenue_90d) AS removed_revenue_90d,
    SUM(closing_balance) AS removed_balance
FROM removed_user
GROUP BY 1,2
    ),

    revenue_buckets AS (
SELECT '01. <150' AS revenue_bucket
UNION ALL
SELECT '02. <1k'
UNION ALL
SELECT '03. <2.5k'
UNION ALL
SELECT '04. <10k'
UNION ALL
SELECT '05. >=10k'
    )

SELECT
    c.dt,
    b.revenue_bucket as region,
    COALESCE(f.purchaser_count,0) AS purchaser_count,
    COALESCE(f.revenue_90d,0)
        / NULLIF(SUM(COALESCE(f.revenue_90d,0)) OVER (PARTITION BY c.dt),0)
        AS revenue_90d_contribution,
    COALESCE(f.purchaser_balance,0) AS purchaser_balance,
    COALESCE(a.added_user_count,0) AS added_user_count,
    COALESCE(a.added_balance,0) AS added_balance,
    COALESCE(r.removed_user_count,0) AS removed_user_count,
    COALESCE(r.removed_balance,0) AS removed_balance
FROM calendar c
         CROSS JOIN revenue_buckets b
         LEFT JOIN daily_frame f
                   ON f.report_dt = c.dt
                       AND f.revenue_bucket = b.revenue_bucket
         LEFT JOIN daily_added a
                   ON a.report_dt = c.dt
                       AND a.revenue_bucket = b.revenue_bucket
         LEFT JOIN daily_removed r
                   ON r.report_dt = c.dt
                       AND r.revenue_bucket = b.revenue_bucket
where c.dt >= current_date - 90
ORDER BY c.dt,b.revenue_bucket;