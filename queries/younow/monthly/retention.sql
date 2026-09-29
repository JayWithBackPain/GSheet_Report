DROP TABLE IF EXISTS daily_new_users_temp;
CREATE TEMP TABLE daily_new_users_temp AS
SELECT
    datE_trunc('day',da.day) as dt,
    case when ud.locale in ('en','es','me') then ud.locale else 'Others' end as locale,
    case when ud.country in ('US','CA') then true else false end as is_na,
    da.userid,
    case when da.userdays = 0 then true else false end as is_new
FROM dailyactives da
         LEFT JOIN users_data ud ON da.userid = ud.userid
WHERE da.day >= ADD_MONTHS(DATE_TRUNC('month', current_date), -1) - INTERVAL '30 days';

WITH
-- Step 2: 地區擴展 (Global + 各國家)
regional_base AS (
    SELECT dt,'global' AS region,userid,is_new FROM daily_new_users_temp
    UNION ALL
    SELECT dt,'na' AS region,userid,is_new FROM daily_new_users_temp where is_na
    union all
    SELECT dt,locale AS region,userid,is_new FROM daily_new_users_temp
),

-- Step 3: 計算每個 Cohort 在 D7 與 D30 的留存人數
cohort_metrics AS (
    SELECT
        c.dt AS dt,
        c.region,
        -- 分母
        COUNT(DISTINCT c.userid) AS total_users,
        -- D1 分子 (與第 1 天活躍紀錄 join)
        count(distinct case when r1.userid is not null then c.userid end) as ret_cnt_d1
    FROM regional_base c
             -- 關聯 D1 活躍
             LEFT JOIN regional_base r1
                       ON c.userid = r1.userid AND r1.dt = c.dt + INTERVAL '1 days'
where c.is_new
GROUP BY 1, 2
    ),

    swift_date AS (
SELECT
    dt,
    region,
    lag(total_users,1) over (partition by region order by dt) as base_dau,
    lag(ret_cnt_d1,1) over (partition by region order by dt) as d1
FROM cohort_metrics
    )

-- Step 5: 向右對齊 (核心邏輯：D7 取 7天前, D30 取 30天前)
SELECT
    date_trunc('month',dt) as dt,
    region,
    sum(d1)::float/sum(base_dau) as d1
FROM swift_date d
group by 1,2