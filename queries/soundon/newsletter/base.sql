WITH params AS (
    SELECT DATE_TRUNC(DATE_SUB(CURRENT_DATE(), INTERVAL 3 MONTH), MONTH) AS start_date
),

     daily_user_actions AS (
         SELECT
    DATE(timestamp) AS dt,
    userId,
    LOGICAL_OR(event_name = 'newsletter_page_view') AS is_page_view,
    LOGICAL_OR(event_name = 'newsletter_create_click') AS is_click_create,
    LOGICAL_OR(event_name = 'newsletter_action' AND action_type IN ('schedule', 'draft')) AS is_draft_n_schedule,
    LOGICAL_OR(event_name = 'newsletter_action' AND action_type = 'send') AS is_send
FROM `soundon_api_v2.newsletter_events`, params
WHERE timestamp >= TIMESTAMP(DATE_SUB(params.start_date, INTERVAL 28 DAY))
GROUP BY 1, 2
    ),

    user_category_activity AS (
SELECT dt, userId, 'page_view' AS category FROM daily_user_actions WHERE is_page_view
UNION ALL
SELECT dt, userId, 'click_create' AS category FROM daily_user_actions WHERE is_click_create
UNION ALL
SELECT dt, userId, 'draft_n_schedule' AS category FROM daily_user_actions WHERE is_draft_n_schedule
UNION ALL
SELECT dt, userId, 'send' AS category FROM daily_user_actions WHERE is_send
    ),

    calendar AS (
SELECT dt
FROM params,
    UNNEST(GENERATE_DATE_ARRAY(params.start_date, CURRENT_DATE())) AS dt
    ),

    categories AS (
SELECT category FROM UNNEST(['page_view', 'click_create', 'draft_n_schedule', 'send']) AS category
    ),

    daily_category_dau AS (
SELECT
    dt,
    category,
    COUNT(DISTINCT userId) AS dau
FROM user_category_activity
GROUP BY 1, 2
    ),

    rolling_28d_dau AS (
SELECT
    c.dt,
    cat.category,
    COUNT(DISTINCT act.userId) AS dau_28d
FROM calendar c
    CROSS JOIN categories cat
    LEFT JOIN user_category_activity act
ON act.category = cat.category
    AND act.dt BETWEEN DATE_SUB(c.dt, INTERVAL 27 DAY) AND c.dt
GROUP BY 1, 2
    )

SELECT
    r.dt,
    'global' as region,
    sum(case when r.category = 'page_view' then d.dau else 0 end) AS daily_page_view,
    sum(case when r.category = 'page_view' then r.dau_28d else 0 end) AS rolling_page_view,
    sum(case when r.category = 'send' then d.dau else 0 end) AS daily_send,
    sum(case when r.category = 'send' then r.dau_28d else 0 end) AS rolling_send,
    sum(case when r.category = 'draft_n_schedule' then d.dau else 0 end) AS daily_draft_n_schedule,
    sum(case when r.category = 'draft_n_schedule' then r.dau_28d else 0 end) AS rolling_draft_n_schedule,
    sum(case when r.category = 'click_create' then d.dau else 0 end) AS daily_click_create,
    sum(case when r.category = 'click_create' then r.dau_28d else 0 end) AS rolling_click_create
FROM rolling_28d_dau r
         LEFT JOIN daily_category_dau d
                   ON r.dt = d.dt AND r.category = d.category
group by 1,2;