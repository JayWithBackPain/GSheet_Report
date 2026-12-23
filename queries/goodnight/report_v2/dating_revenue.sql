with params as (
    select current_date-5 as start_dt
),

-- 1) 價格表去重：如果同一個 product_id 有多筆價格紀錄，直接 join 會讓 revenue 重複加總
     ppr as (
         select product_id, max(unit) as unit
         from product_price_records
         group by 1
     ),

-- 2) 購買：每人 × 每天 × 產品 × 方案週期
     purchase as (
         select
             date_trunc('day', sp.purchased_at)::date as dt,
             sp.user_id,
             case when lower(sp.product_id) like '%premium%'   then 'premium'
                  when lower(sp.product_id) like '%spotlight%' then 'spotlight'
                  else 'vip' end                               as product_type,
             case when ppr.unit = 1                          then 'week'
                  when ppr.unit = 2                          then 'month'
                  when lower(sp.product_id) ~ '[0-9]+m'      then 'month'
                  when lower(sp.product_id) ~ '[0-9]+w'      then 'week'
                  else 'others' end                            as period,
             sum(sp.usd_price)                                 as revenue
         from fact.subscription_purchase sp
                  left join ppr on sp.product_id = ppr.product_id
         where sp.purchased_at >= (select start_dt from params)
         group by 1, 2, 3, 4
     ),

-- 3) 會籍到期日：多往前抓 7 天，第一週才判斷得到續訂
     expiry as (
         select distinct
             user_id,
             date_trunc('day', expired_at)::date as expired_date
         from fact.memberships
         where expired_at >= (select dateadd(day, -7, start_dt) from params)
     ),

-- 4) 購買當天往前 7 天內（含當天）有會籍到期 → 續訂
     renewal as (
         select ud.dt, ud.user_id
         from (select distinct dt, user_id from purchase) ud
                  join expiry e
                       on e.user_id = ud.user_id
                           and e.expired_date between dateadd(day, -7, ud.dt) and ud.dt
         group by 1, 2
     ),

-- 5) Payer type：new → renewal（spotlight 除外）→ awoken
     seg as (
         select
             p.*,
             case when u.country_code in ('TW','HK','KR','JP','TH','US')
                      then u.country_code else 'ROW' end                      as region,
             case
                 when datediff(day, u.created_at::date, p.dt) < 30           then 'new'
                 when p.product_type <> 'spotlight' and r.user_id is not null then 'renewal'
                 else 'awoken'
                 end                                                          as payer_type
         from purchase p
                  left join prod_pg_users u on p.user_id = u.id
                  left join renewal r      on r.user_id = p.user_id and r.dt = p.dt
     ),

     seg_all as (
         select dt, region,   user_id, product_type, period, revenue, payer_type from seg
         union all
         select dt, 'global', user_id, product_type, period, revenue, payer_type from seg
     )

select
    dt,
    region,

    -- ===== Total =====
    sum(revenue)                                                                                                         as revenue_total,
    count(distinct user_id)                                                                                              as payers_total,

    -- ===== premium =====
    sum(case when product_type='premium' then revenue else 0 end)                                                        as premium_revenue,
    count(distinct case when product_type='premium' then user_id end)                                                    as premium_payers,

    sum(case when product_type='premium' and period='week' then revenue else 0 end)                                      as premium_weekly_revenue,
    count(distinct case when product_type='premium' and period='week' then user_id end)                                  as premium_weekly_payers,
    sum(case when product_type='premium' and period='week'  and payer_type='new'     then revenue else 0 end)            as premium_week_new,
    count(distinct case when product_type='premium' and period='week'  and payer_type='new'     then user_id end)        as premium_week_new_payers,
    sum(case when product_type='premium' and period='week'  and payer_type='renewal' then revenue else 0 end)            as premium_week_renewal,
    count(distinct case when product_type='premium' and period='week'  and payer_type='renewal' then user_id end)        as premium_week_renewal_payers,
    sum(case when product_type='premium' and period='week'  and payer_type='awoken'  then revenue else 0 end)            as premium_week_awoken,
    count(distinct case when product_type='premium' and period='week'  and payer_type='awoken'  then user_id end)        as premium_week_awoken_payers,

    sum(case when product_type='premium' and period='month' then revenue else 0 end)                                     as premium_monthly_revenue,
    count(distinct case when product_type='premium' and period='month' then user_id end)                                 as premium_monthly_payers,
    sum(case when product_type='premium' and period='month' and payer_type='new'     then revenue else 0 end)            as premium_month_new,
    count(distinct case when product_type='premium' and period='month' and payer_type='new'     then user_id end)        as premium_month_new_payers,
    sum(case when product_type='premium' and period='month' and payer_type='renewal' then revenue else 0 end)            as premium_month_renewal,
    count(distinct case when product_type='premium' and period='month' and payer_type='renewal' then user_id end)        as premium_month_renewal_payers,
    sum(case when product_type='premium' and period='month' and payer_type='awoken'  then revenue else 0 end)            as premium_month_awoken,
    count(distinct case when product_type='premium' and period='month' and payer_type='awoken'  then user_id end)        as premium_month_awoken_payers,

    -- ===== vip =====
    sum(case when product_type='vip' then revenue else 0 end)                                                            as vip_revenue,
    count(distinct case when product_type='vip' then user_id end)                                                        as vip_payers,

    sum(case when product_type='vip' and period='week' then revenue else 0 end)                                          as vip_weekly_revenue,
    count(distinct case when product_type='vip' and period='week' then user_id end)                                      as vip_weekly_payers,
    sum(case when product_type='vip' and period='week'  and payer_type='new'     then revenue else 0 end)                as vip_week_new,
    count(distinct case when product_type='vip' and period='week'  and payer_type='new'     then user_id end)            as vip_week_new_payers,
    sum(case when product_type='vip' and period='week'  and payer_type='renewal' then revenue else 0 end)                as vip_week_renewal,
    count(distinct case when product_type='vip' and period='week'  and payer_type='renewal' then user_id end)            as vip_week_renewal_payers,
    sum(case when product_type='vip' and period='week'  and payer_type='awoken'  then revenue else 0 end)                as vip_week_awoken,
    count(distinct case when product_type='vip' and period='week'  and payer_type='awoken'  then user_id end)            as vip_week_awoken_payers,

    sum(case when product_type='vip' and period='month' then revenue else 0 end)                                         as vip_monthly_revenue,
    count(distinct case when product_type='vip' and period='month' then user_id end)                                     as vip_monthly_payers,
    sum(case when product_type='vip' and period='month' and payer_type='new'     then revenue else 0 end)                as vip_month_new,
    count(distinct case when product_type='vip' and period='month' and payer_type='new'     then user_id end)            as vip_month_new_payers,
    sum(case when product_type='vip' and period='month' and payer_type='renewal' then revenue else 0 end)                as vip_month_renewal,
    count(distinct case when product_type='vip' and period='month' and payer_type='renewal' then user_id end)            as vip_month_renewal_payers,
    sum(case when product_type='vip' and period='month' and payer_type='awoken'  then revenue else 0 end)                as vip_month_awoken,
    count(distinct case when product_type='vip' and period='month' and payer_type='awoken'  then user_id end)            as vip_month_awoken_payers,

    -- ===== Spotlight =====
    sum(case when product_type='spotlight' then revenue else 0 end)                                                      as spotlight_revenue,
    count(distinct case when product_type='spotlight' then user_id end)                                                  as spotlight_payers,
    sum(case when product_type='spotlight' and payer_type='new'    then revenue else 0 end)                              as spotlight_new,
    count(distinct case when product_type='spotlight' and payer_type='new'    then user_id end)                          as spotlight_new_payers,
    sum(case when product_type='spotlight' and payer_type='awoken' then revenue else 0 end)                              as spotlight_awoken,
    count(distinct case when product_type='spotlight' and payer_type='awoken' then user_id end)                          as spotlight_awoken_payers,

    -- ===== 對帳用：period = others 的訂閱 =====
    sum(case when product_type='vip'     and period='others' then revenue else 0 end)                                    as vip_others_revenue,
    count(distinct case when product_type='vip'     and period='others' then user_id end)                                as vip_others_payers,
    sum(case when product_type='premium' and period='others' then revenue else 0 end)                                    as premium_others_revenue,
    count(distinct case when product_type='premium' and period='others' then user_id end)                                as premium_others_payers
from seg_all
where dt < current_date
group by dt, region
order by dt, region;