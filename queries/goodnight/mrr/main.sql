WITH RECURSIVE calendar(dt) AS (
    SELECT DATE_TRUNC('month', DATEADD(month, -3, CURRENT_DATE))::DATE
    UNION ALL
    SELECT (dt + INTERVAL '1 day')::DATE
    FROM calendar
    WHERE dt < CURRENT_DATE
),

               base_activity AS (
                   SELECT
                       dt,
                       CASE WHEN country_code = 'TW' THEN 'TW' ELSE 'Others' END AS region,
                       user_id,
                       day_index,
                       COALESCE(can_purchasing_dim.revenue, 0) AS can_revenue,
                       COALESCE(sub_purchasing_dim.revenue, 0) AS sub_revenue
                   FROM datamart.daily_user_activities
                   -- MRR 需滾動過去 60 天，所以底表自動從報表起點再往前推 60 天
                   WHERE dt >= (SELECT MIN(dt) - INTERVAL '60 days' FROM calendar)
    ),

-- =========================================================
-- 模組 A：Traffic (生命週期流量模型)
-- =========================================================
    traffic_events AS (
SELECT
    user_id,
    region,
    dt,
    day_index,
    LAG(dt) OVER (PARTITION BY user_id ORDER BY dt) AS prev_active_dt,
    LEAD(dt) OVER (PARTITION BY user_id ORDER BY dt) AS next_active_dt
FROM base_activity
    ),

    traffic_projection AS (
-- 狀態 1: 當日有真實上線的活躍分類
SELECT
    dt,
    region,
    CASE
    WHEN day_index = 0 THEN 'new'
    WHEN dt - prev_active_dt <= 7 THEN 'retaining'
    WHEN dt - prev_active_dt > 30 AND day_index >= 30 THEN 'resurrected'
    ELSE 'other_active'
    END AS traffic_state
FROM traffic_events
-- [動態邊界]：只保留落在報表區間內的上線紀錄
WHERE dt >= (SELECT MIN(dt) FROM calendar)

UNION ALL

-- 狀態 2: Sleeping (剛好第 8 天未活躍)
SELECT
    (dt + INTERVAL '8 days')::DATE AS dt,
    region,
    'sleeping' AS traffic_state
FROM traffic_events
WHERE (next_active_dt IS NULL OR next_active_dt > dt + 8)
-- [動態邊界]：只允許投射結果落在報表區間內，大幅減少冗餘資料
  AND (dt + INTERVAL '8 days')::DATE BETWEEN (SELECT MIN(dt) FROM calendar) AND CURRENT_DATE

UNION ALL

-- 狀態 3: Churned Traffic (剛好第 30 天未活躍)
SELECT
    (dt + INTERVAL '30 days')::DATE AS dt,
    region,
    'churned' AS traffic_state
FROM traffic_events
WHERE (next_active_dt IS NULL OR next_active_dt > dt + 30)
-- [動態邊界]：同上，控制幽靈紀錄的產生範圍
  AND (dt + INTERVAL '30 days')::DATE BETWEEN (SELECT MIN(dt) FROM calendar) AND CURRENT_DATE
    ),

    traffic_agg AS (
SELECT
    dt,
    region,
    SUM(CASE WHEN traffic_state = 'new' THEN 1 ELSE 0 END) AS traffic_new,
    SUM(CASE WHEN traffic_state = 'retaining' THEN 1 ELSE 0 END) AS traffic_retaining,
    SUM(CASE WHEN traffic_state = 'resurrected' THEN 1 ELSE 0 END) AS traffic_resurrected,
    SUM(CASE WHEN traffic_state = 'sleeping' THEN 1 ELSE 0 END) AS traffic_sleeping,
    SUM(CASE WHEN traffic_state = 'churned' THEN 1 ELSE 0 END) AS traffic_churned
FROM traffic_projection
GROUP BY 1, 2
    ),

-- =========================================================
-- 模組 B：Revenue MRR (滾動營收模型)
-- =========================================================
    rolling_revenue AS (
SELECT
    c.dt,
    b.user_id,
    b.region,
    SUM(CASE WHEN b.dt = c.dt AND b.day_index < 30 THEN b.can_revenue ELSE 0 END) AS new_can_revenue_today,
    SUM(CASE WHEN b.dt BETWEEN c.dt - 30 AND c.dt - 1 THEN b.can_revenue ELSE 0 END) AS can_rev_past_30d,
    SUM(CASE WHEN b.dt BETWEEN c.dt - 60 AND c.dt - 31 THEN b.can_revenue ELSE 0 END) AS can_rev_prev_30d,

    SUM(CASE WHEN b.dt = c.dt AND b.day_index < 30 THEN b.sub_revenue ELSE 0 END) AS new_sub_revenue_today,
    SUM(CASE WHEN b.dt BETWEEN c.dt - 30 AND c.dt - 1 THEN b.sub_revenue ELSE 0 END) AS sub_rev_past_30d,
    SUM(CASE WHEN b.dt BETWEEN c.dt - 60 AND c.dt - 31 THEN b.sub_revenue ELSE 0 END) AS sub_rev_prev_30d
FROM calendar c
    JOIN base_activity b
ON b.dt BETWEEN c.dt - 60 AND c.dt
    AND (b.sub_revenue > 0 OR b.can_revenue > 0)
GROUP BY 1, 2, 3
    ),

    revenue_agg AS (
SELECT
    dt,
    region,
    -- 1. Sub Revenue
    SUM(new_sub_revenue_today) AS sub_revenue_new,
    sum(CASE WHEN sub_rev_prev_30d = 0 and new_sub_revenue_today = 0 THEN sub_rev_past_30d / 30.0 ELSE 0 END) AS sub_revenue_resurrected,
    SUM(CASE WHEN sub_rev_prev_30d > 0 AND sub_rev_past_30d = 0 THEN sub_rev_prev_30d / 30.0 ELSE 0 END) AS sub_revenue_churned,
    SUM(CASE WHEN sub_rev_past_30d >= sub_rev_prev_30d AND sub_rev_prev_30d > 0 THEN (sub_rev_past_30d - sub_rev_prev_30d) / 30.0 ELSE 0 END) AS sub_revenue_expansion,
    SUM(CASE WHEN sub_rev_past_30d < sub_rev_prev_30d AND sub_rev_past_30d > 0 THEN (sub_rev_prev_30d - sub_rev_past_30d) / 30.0 ELSE 0 END) AS sub_revenue_contraction,

    -- 2. Can Revenue
    SUM(new_can_revenue_today) AS can_revenue_new,
    sum(CASE WHEN can_rev_prev_30d = 0 and new_can_revenue_today = 0 THEN can_rev_past_30d / 30.0 ELSE 0 END) AS can_revenue_resurrected,
    SUM(CASE WHEN can_rev_prev_30d > 0 AND can_rev_past_30d = 0 THEN can_rev_prev_30d / 30.0 ELSE 0 END) AS can_revenue_churned,
    SUM(CASE WHEN can_rev_past_30d >= can_rev_prev_30d AND can_rev_prev_30d > 0 THEN (can_rev_past_30d - can_rev_prev_30d) / 30.0 ELSE 0 END) AS can_revenue_expansion,
    SUM(CASE WHEN can_rev_past_30d < can_rev_prev_30d AND can_rev_past_30d > 0 THEN (can_rev_prev_30d - can_rev_past_30d) / 30.0 ELSE 0 END) AS can_revenue_contraction
FROM rolling_revenue
GROUP BY 1, 2
    )

-- =========================================================
-- 最終聚合
-- =========================================================
SELECT
    COALESCE(t.dt, r.dt) AS dt,
    COALESCE(t.region, r.region) AS region,

    COALESCE(t.traffic_new, 0) AS traffic_new,
    COALESCE(t.traffic_retaining, 0) AS traffic_retaining,
    COALESCE(t.traffic_resurrected, 0) AS traffic_resurrected,
    COALESCE(t.traffic_sleeping, 0) AS traffic_sleeping,
    COALESCE(t.traffic_churned, 0) AS traffic_churned,

    ROUND(COALESCE(r.sub_revenue_new, 0)::NUMERIC, 2) AS sub_revenue_new,
    round(coalesce(r.sub_revenue_resurrected,0)::NUMERIC,2) as sub_revenue_resurrected,
    ROUND(COALESCE(r.sub_revenue_expansion, 0)::NUMERIC, 2) AS sub_revenue_expansion,
    ROUND(COALESCE(r.sub_revenue_contraction, 0)::NUMERIC, 2) AS sub_revenue_contraction,
    ROUND(COALESCE(r.sub_revenue_churned, 0)::NUMERIC, 2) AS sub_revenue_churned,

    ROUND(COALESCE(r.can_revenue_new, 0)::NUMERIC, 2) AS can_revenue_new,
    round(coalesce(r.can_revenue_resurrected,0)::NUMERIC,2) as can_revenue_resurrected,
    ROUND(COALESCE(r.can_revenue_expansion, 0)::NUMERIC, 2) AS can_revenue_expansion,
    ROUND(COALESCE(r.can_revenue_contraction, 0)::NUMERIC, 2) AS can_revenue_contraction,
    ROUND(COALESCE(r.can_revenue_churned, 0)::NUMERIC, 2) AS can_revenue_churned

FROM traffic_agg t
         FULL OUTER JOIN revenue_agg r
                         ON t.dt = r.dt AND t.region = r.region
ORDER BY 1 DESC, 2;