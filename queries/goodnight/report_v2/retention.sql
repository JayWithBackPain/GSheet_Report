with recursive
    params(start_dt, end_dt) as (
        select
            date_trunc('month',current_date-1)::date,
            dateadd(day, -1, current_date)::date
    ),

    calendar(dt) as (
        select start_dt from params
        union all
        select dateadd(day, 1, c.dt)::date
        from calendar c
        where c.dt < (select least(end_dt, dateadd(day, -1, current_date)::date) from params)
    ),

-- 1) 底表：dt = cohort_date + retention_days（留存發生的那一天）
    retention_base as (
        select
            dateadd(day, retention_days, cohort_date)::date                as dt,
            case when region in ('TW','HK','KR','JP','TH','US')
                     then region else 'ROW' end                                 as region,
            case
                when account_age_group = 'new'                              then 'new'
                when account_age_group in ('3 days', '1 week', '1 month')   then 'growing'   -- <= 30d
                else 'retained'                                                               -- > 30d（含 old account）
                end                                                             as age_group,
            retention_days,
            sum(retained_users)                                             as ret_cnt,
            sum(cohort_users)                                               as cohort_cnt
        from datamart.retention_source
        where retention_days in (1, 3, 7, 30)
          and cohort_date >= (select dateadd(day, -30, start_dt)::date from params)
          and cohort_date <= (select end_dt from params)
          and dateadd(day, retention_days, cohort_date)::date
    between (select start_dt from params)
    and (select least(end_dt, dateadd(day, -1, current_date)::date) from params)
group by 1, 2, 3, 4
    ),

-- 2) 各 region + global（global 用人數加總，不是平均比例），欄位明確列出
    retention_all as (
select dt, region,   age_group, retention_days, ret_cnt, cohort_cnt from retention_base
union all
select dt, 'global', age_group, retention_days, ret_cnt, cohort_cnt from retention_base
    ),

-- 3) 日期 × region 骨架：沒資料的日子也保留一列（值為 NULL）
    grid as (
select c.dt, g.region
from calendar c
    cross join (select distinct region from retention_all) g
    )

select
    g.dt,
    g.region,

    -- D1
    sum(case when age_group = 'new'      and retention_days = 1  then ret_cnt end)::float
        / nullif(sum(case when age_group = 'new'      and retention_days = 1  then cohort_cnt end), 0) as d1_new_users,
    sum(case when age_group = 'growing'  and retention_days = 1  then ret_cnt end)::float
        / nullif(sum(case when age_group = 'growing'  and retention_days = 1  then cohort_cnt end), 0) as d1_growing_users,
    sum(case when age_group = 'retained' and retention_days = 1  then ret_cnt end)::float
        / nullif(sum(case when age_group = 'retained' and retention_days = 1  then cohort_cnt end), 0) as d1_retained_users,

    -- D3
    sum(case when age_group = 'new'      and retention_days = 3  then ret_cnt end)::float
        / nullif(sum(case when age_group = 'new'      and retention_days = 3  then cohort_cnt end), 0) as d3_new_users,
    sum(case when age_group = 'growing'  and retention_days = 3  then ret_cnt end)::float
        / nullif(sum(case when age_group = 'growing'  and retention_days = 3  then cohort_cnt end), 0) as d3_growing_users,
    sum(case when age_group = 'retained' and retention_days = 3  then ret_cnt end)::float
        / nullif(sum(case when age_group = 'retained' and retention_days = 3  then cohort_cnt end), 0) as d3_retained_users,

    -- D7
    sum(case when age_group = 'new'      and retention_days = 7  then ret_cnt end)::float
        / nullif(sum(case when age_group = 'new'      and retention_days = 7  then cohort_cnt end), 0) as d7_new_users,
    sum(case when age_group = 'growing'  and retention_days = 7  then ret_cnt end)::float
        / nullif(sum(case when age_group = 'growing'  and retention_days = 7  then cohort_cnt end), 0) as d7_growing_users,
    sum(case when age_group = 'retained' and retention_days = 7  then ret_cnt end)::float
        / nullif(sum(case when age_group = 'retained' and retention_days = 7  then cohort_cnt end), 0) as d7_retained_users,

    -- D30
    sum(case when age_group = 'new'      and retention_days = 30 then ret_cnt end)::float
        / nullif(sum(case when age_group = 'new'      and retention_days = 30 then cohort_cnt end), 0) as d30_new_users,
    sum(case when age_group = 'growing'  and retention_days = 30 then ret_cnt end)::float
        / nullif(sum(case when age_group = 'growing'  and retention_days = 30 then cohort_cnt end), 0) as d30_growing_users,
    sum(case when age_group = 'retained' and retention_days = 30 then ret_cnt end)::float
        / nullif(sum(case when age_group = 'retained' and retention_days = 30 then cohort_cnt end), 0) as d30_retained_users
from grid g
         left join retention_all r
                   on r.dt = g.dt
                       and r.region = g.region
group by g.dt, g.region
order by g.dt desc, g.region;