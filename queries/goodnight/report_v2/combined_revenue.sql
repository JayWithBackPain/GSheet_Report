with params as (
    select current_Date - 5 as start_dt
),
-- 1) 每人每天彙總：每個 user 一天只會有一列
--    多抓 7 天，讓報表第一天也能判斷 repeating
     user_day as (
         select
             user_id,
             dt,
             sum(coalesce(can_purchasing_dim.revenue::decimal(38,2),0))+sum(coalesce(sub_purchasing_dim.revenue::decimal(38,2),0)) as day_revenue
         from datamart.daily_user_activities
         where dt >= (select dateadd(day, -7, start_dt) from params)
            and (can_purchasing_dim.revenue is not null or sub_purchasing_dim.revenue is not null)
         group by 1, 2
     ),

-- 2) 取上一次購買日
     user_day_prev as (
         select
             ud.*,
             lag(ud.dt) over (partition by ud.user_id order by ud.dt) as prev_dt
         from user_day ud
     ),
-- 3) 分群：payer property 與 amount tier
     seg as (
         select
             p.dt,
             case when ppu.country_code in ('TW','HK','KR','JP','TH','US')
                      then ppu.country_code else 'ROW'
                 end as region,
             p.user_id,
             p.day_revenue,
             case
                 when datediff(day, ppu.created_at::date, p.dt) < 30 then 'new'
                 when datediff(day, p.prev_dt, p.dt) < 7 then 'repeating'
                 else 'awoken'
                 end as payer_type,
             case
                 when p.day_revenue < 5   then 'tiny'
                 when p.day_revenue < 30  then 'small'
                 when p.day_revenue < 150 then 'median'
                 else 'large'
                 end as amount_tier
         from user_day_prev p
                  left join prod_pg_users ppu on p.user_id = ppu.id
         where p.dt >= (select start_dt from params)
     ),

-- 4) 各 region + global 一起算，不用再對每個欄位各寫一次 sum
     seg_all as (
         select dt, region,   user_id, day_revenue, payer_type, amount_tier from seg
         union all
         select dt, 'global', user_id, day_revenue, payer_type, amount_tier from seg
     ),

     agg as (
         select
             dt,
             region,

             -- Cans Revenue
             sum(day_revenue)                                                        as revenue,
             sum(case when payer_type  = 'new'       then day_revenue else 0 end)    as revenue_new,
             sum(case when payer_type  = 'repeating' then day_revenue else 0 end)    as revenue_repeating,
             sum(case when payer_type  = 'awoken'    then day_revenue else 0 end)    as revenue_awoken,
             sum(case when amount_tier = 'tiny'      then day_revenue else 0 end)    as revenue_tiny,
             sum(case when amount_tier = 'small'     then day_revenue else 0 end)    as revenue_small,
             sum(case when amount_tier = 'median'    then day_revenue else 0 end)    as revenue_median,
             sum(case when amount_tier = 'large'     then day_revenue else 0 end)    as revenue_large,

             -- Payers
             count(distinct user_id)                                                 as payers,
             count(distinct case when payer_type  = 'new'       then user_id end)    as payers_new,
             count(distinct case when payer_type  = 'repeating' then user_id end)    as payers_repeating,
             count(distinct case when payer_type  = 'awoken'    then user_id end)    as payers_awoken,
             count(distinct case when amount_tier = 'tiny'      then user_id end)    as payers_tiny,
             count(distinct case when amount_tier = 'small'     then user_id end)    as payers_small,
             count(distinct case when amount_tier = 'median'    then user_id end)    as payers_median,
             count(distinct case when amount_tier = 'large'     then user_id end)    as payers_large
         from seg_all
         group by 1, 2
     )

select
    a.*,
    a.revenue::decimal(18,4) / nullif(a.payers, 0)   as arppu
from agg a
order by a.dt, a.region;