with recursive
    params(start_dt, end_dt) as (
        select
            dateadd(month, -1, date_trunc('month', current_date))::date,
            dateadd(day, -1, current_date)::date
    ),

-- 報表日期軸：start_dt ~ end_dt（最晚到昨天）
    calendar(dt) as (
        select start_dt from params
        union all
        select dateadd(day, 1, c.dt)::date
        from calendar c
        where c.dt < (select least(end_dt, dateadd(day, -1, current_date)::date) from params)
    ),

-- 每人每天一列：往前多抓 29 天給 30 日滾動窗
    raw_dau as (
        select distinct
            dt,
            case when country_code in ('TW','HK','KR','JP','TH','US')
                     then country_code else 'ROW' end as region,
            user_id
        from datamart.daily_user_activities
        where dt >= (select dateadd(day, -29, start_dt)::date from params)
          and dt <= (select end_dt from params)
    ),

    all_dau as (
        select dt, region, user_id from raw_dau
        union all
        select distinct dt, 'global', user_id from raw_dau   -- distinct：同一天跨 region 的人 global 只算一次
    ),

-- 骨架從 all_dau 取 region，才會包含 global
    grid as (
        select c.dt, g.region
        from calendar c
                 cross join (select distinct region from all_dau) g
    )

select
    c.dt,
    c.region,
    count(distinct case when r.dt >= dateadd(day, -6, c.dt)::date then r.user_id end) as rolling_7d_wau,
    count(distinct r.user_id)                                                           as rolling_30d_mau
from grid c
         left join all_dau r
                   on r.region = c.region
                       and r.dt between dateadd(day, -29, c.dt)::date and c.dt
group by 1, 2
order by 1 desc, 2;