with daily_agg as (
    select
        date_trunc('day', st.datecreated)::date as event_date,
        sum(amountdollars) as total_cost,
        sum(amountbars) as total_bars
    from store_transaction st
             left join users_data ud on st.userid = ud.userid
    where st.datecreated >= DATE_TRUNC('month', DATEADD(month, -1, CURRENT_DATE)) - interval '30 days' -- 為了讓1/1也有完整的Rolling數據
    AND status IN ('AUTHORIZED','COMPLETED')
    and terminated = 0
    and productid not in (155,154)
group by 1
    ),
    rolling_ratio as (
select
    event_date as dt,
    sum(total_cost) over (order by event_date rows between 29 preceding and current row)::float/sum(total_bars) over (order by event_date rows between 29 preceding and current row) as daily_ratio
from daily_agg
    ),
    bar_spent as (
SELECT
    date_trunc('month', combined.datecreated) as mt,
    case when ud.locale in ('en','es','me') then ud.locale else 'Others' end as locale,
    case when ud.country in ('US','CA') then true else false end as is_na,
    combined.userid,
    SUM(total_bars*daily_ratio) as total_bars,
    sum(case when spent_type = 'gift' then total_bars*daily_ratio else 0 end) as total_gift_spent,
    sum(case when spent_type = 'badge' then total_bars*daily_ratio else 0 end) as total_badge_spent
FROM (
    -- Goodie 消費
    SELECT
    datecreated,
    fromuserid as userid,
    amountbars as total_bars,
    'gift' as spent_type
    FROM public.goodie_transaction
    WHERE status IN ('DELIVERED','FRAUD')
    AND amountbars <> 0
    AND objecttype <> 'SPIN_FREE'
    and touserid not in (60774865,60080959)
    UNION ALL

    -- Store 消費
    SELECT
    datecreated,
    userid,
    -1 * amountbars as total_bars,
    case when sp.id > 163 then 'badge' else null end as spent_type
    FROM store_transaction st
    left join store_product sp on st.productid = sp.id
    WHERE  productid <> 50
    AND status IN ('AUTHORIZED','COMPLETED')
    AND amountbars < 0
    and touserid not in (60774865,60080959)
    ) combined

    left join users_data ud on combined.userid = ud.userid
    left join rolling_ratio rr on date_trunc('day', combined.datecreated) = rr.dt
where combined.datecreated >= DATE_TRUNC('month', DATEADD(month, -1, CURRENT_DATE))
GROUP BY 1,2,3,4
    ),

    global_agg as (
select
    mt as dt,
    'global' as region,
    sum(total_bars) as total_spent,
    sum(total_gift_spent) as total_gift_spent,
    sum(total_badge_spent) as total_badge_spent
from bar_spent
group by 1,2
    ),
    regional_agg as (
select
    mt as dt,
    locale as region,
    sum(total_bars) as total_spent,
    sum(total_gift_spent) as total_gift_spent,
    sum(total_badge_spent) as total_badge_spent
from bar_spent
group by 1,2
    ),
    na_agg as (
select
    mt as dt,
    'na' as region,
    sum(total_bars) as total_spent,
    sum(total_gift_spent) as total_gift_spent,
    sum(total_badge_spent) as total_badge_spent
from bar_spent
where is_na
group by 1,2
    )

select * from global_agg
union all
select * from regional_agg
union all
select * from na_agg