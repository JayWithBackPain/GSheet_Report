with recursive
    params(start_date) as (
        select date_trunc('month',current_date - 1)::date
    ),

-- 資料起點：要同時滿足 MTD（月初）和 Rolling 30D（往前 29 天）
-- 結束日：台北時間的昨天
    bounds as (
        select
            least(date_trunc('month', start_date)::date,
                  dateadd(day, -29, start_date)::date)                               as data_start,
            start_date
        from params
    ),

-- 連續日期軸：Redshift 的 window 只支援 ROWS，日期不能有缺口，Rolling 30D 才會正確
    calendar(dt) as (
        select data_start from bounds
        union all
        select dateadd(day, 1, c.dt)::date
        from calendar c
        where c.dt < current_date
    ),

-- 月匯率（假設 currency = 1 USD 兌多少 TWD）
-- 每個月的匯率適用到下一筆月份為止：當月匯率還沒更新時，沿用最近一個月
    fx as (
        select
            date_trunc('month', currency_month)::date                                           as fx_month,
            usd_currency                                                                            as usd_twd,
            lead(date_trunc('month', currency_month)::date) over (order by currency_month)      as next_fx_month
        from currency_records
    ),

-- 測試帳號：排除 NULL，避免 NOT IN 遇到 NULL 時整個條件失效
    test_users as (
        select user_id from test_user_records where user_id is not null
    ),

-- 1) 購買
    p as (
        select
            date_trunc('day', purchased_at)::date as dt,
            sum(can_gain)                                              as can_gain,
            sum(usd_price)                                             as revenue_usd
        from fact.can_purchase
        where purchased_at >= (select data_start from bounds)
          and (user_id not in (select user_id from test_users) or user_id = 14364447)
        group by 1
    ),

-- 2) 魅力值
    catnip as (
        select
            date_trunc('day', created_at + interval '8 hours')::date as dt,
            sum(coin)                                                as catnip
        from core.ranking_logs
        where created_at >= (select data_start from bounds) - interval '8 hours'
    and user_id not in (select user_id from test_users)
group by 1
    ),

-- 3) 每日彙總：先用當月匯率把 USD 換成 TWD，再做累加
--    （Rolling 30D 會跨月，必須逐日換算，不能用單一匯率乘總額）
    daily as (
select
    cal.dt,
    coalesce(p.can_gain, 0)                  as can_gain,
    coalesce(p.revenue_usd, 0) * fx.usd_twd  as revenue_twd,
    coalesce(ct.catnip, 0)                   as catnip,
    fx.usd_twd
from calendar cal
    left join p          on p.dt  = cal.dt
    left join catnip ct  on ct.dt = cal.dt
    left join fx         on cal.dt >= fx.fx_month
    and (fx.next_fx_month is null or cal.dt < fx.next_fx_month)
    ),

    windowed as (
        select
            d.*,
            -- 當天
            d.can_gain as daily_can_gain,
            d.revenue_twd as daily_revenue_twd,
            d.catnip as daily_catnip,
            -- MTD
            sum(can_gain)    over (partition by date_trunc('month', dt) order by dt rows unbounded preceding) as mtd_can_gain,
            sum(revenue_twd) over (partition by date_trunc('month', dt) order by dt rows unbounded preceding) as mtd_revenue_twd,
            sum(catnip)      over (partition by date_trunc('month', dt) order by dt rows unbounded preceding) as mtd_catnip,
            -- Rolling 30D（含當天）
            sum(can_gain)    over (order by dt rows between 29 preceding and current row)                      as r30_can_gain,
            sum(revenue_twd) over (order by dt rows between 29 preceding and current row)                      as r30_revenue_twd,
            sum(catnip)      over (order by dt rows between 29 preceding and current row)                      as r30_catnip
        from daily d
    )

select
    w.dt,
    'global' as region,
    -- ===== 罐頭比值（購買時）=====
    -- 當天
    w.daily_can_gain / nullif(w.daily_revenue_twd, 0) as daily_cans_per_twd,
    w.daily_revenue_twd / nullif(w.daily_can_gain, 0)    as daily_twd_per_can,
    -- MTD
    w.mtd_can_gain    / nullif(w.mtd_revenue_twd, 0)  as mtd_cans_per_twd,      -- 1 台幣兌換罐頭
    w.mtd_revenue_twd / nullif(w.mtd_can_gain, 0)     as mtd_twd_per_can,       -- 1 罐頭等值台幣
    -- Rolling 30D
    w.r30_can_gain    / nullif(w.r30_revenue_twd, 0)  as r30_cans_per_twd,
    w.r30_revenue_twd / nullif(w.r30_can_gain, 0)     as r30_twd_per_can,

    -- ===== 魅力值比值 =====
    -- 當天
    w.daily_catnip / nullif(w.daily_revenue_twd, 0) as daily_catnip_per_twd,
    w.daily_revenue_twd / nullif(w.daily_catnip, 0)    as daily_twd_per_catnip,
    -- MTD
    w.mtd_catnip      / nullif(w.mtd_revenue_twd, 0)  as mtd_catnip_per_twd,    -- 1 台幣產出魅力值
    w.mtd_revenue_twd / nullif(w.mtd_catnip, 0)       as mtd_twd_per_catnip,    -- 1 魅力值等值台幣
    -- Rolling 30D
    w.r30_catnip      / nullif(w.r30_revenue_twd, 0)  as r30_catnip_per_twd,
    w.r30_revenue_twd / nullif(w.r30_catnip, 0)       as r30_twd_per_catnip
from windowed w
where w.dt >= (select start_date from bounds) and w.dt < current_date
order by w.dt desc;