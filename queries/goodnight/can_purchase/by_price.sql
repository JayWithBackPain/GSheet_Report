with mysource as (
    select
        date_trunc('day',purchased_at) as dt,
        user_id,
        transaction_id,
        max(usd_price) as price,
        sum(can_gain) as total_can,
        sum(usd_price) as revenue
    from fact.can_purchase
    where purchased_at >= DATEADD(month, -3, DATE_TRUNC('month', CURRENT_DATE))::DATE
group by 1,2,3
    ), agg1 as (
select
    dt,
    case when price < 10 then 'a'
    when price < 30 then 'b'
    when price < 50 then 'c'
    when price < 100 then 'd'
    when price < 1000 then 'e'
    when price < 3000 then 'f'
    when price >= 3000 and price is not null then 'g' end as price_group,
    count(distinct(user_id)) as payers,
    count(distinct(transaction_id)) as txs,
    sum(revenue) as revenue,
    sum(total_can) as cans
from mysource
group by 1,2
    )
select
    dt,
    'global' as region,
    max(case when price_group = 'a' then payers else 0 end) as a_payers,
    max(case when price_group = 'a' then txs else 0 end) as a_txs,
    max(case when price_group = 'a' then revenue else 0 end) as a_revenue,
    max(case when price_group = 'a' then cans else 0 end) as a_cans,
    max(case when price_group = 'b' then payers else 0 end) as b_payers,
    max(case when price_group = 'b' then txs else 0 end) as b_txs,
    max(case when price_group = 'b' then revenue else 0 end) as b_revenue,
    max(case when price_group = 'b' then cans else 0 end) as b_cans,
    max(case when price_group = 'c' then payers else 0 end) as c_payers,
    max(case when price_group = 'c' then txs else 0 end) as c_txs,
    max(case when price_group = 'c' then revenue else 0 end) as c_revenue,
    max(case when price_group = 'c' then cans else 0 end) as c_cans,
    max(case when price_group = 'd' then payers else 0 end) as d_payers,
    max(case when price_group = 'd' then txs else 0 end) as d_txs,
    max(case when price_group = 'd' then revenue else 0 end) as d_revenue,
    max(case when price_group = 'd' then cans else 0 end) as d_cans,
    max(case when price_group = 'e' then payers else 0 end) as e_payers,
    max(case when price_group = 'e' then txs else 0 end) as e_txs,
    max(case when price_group = 'e' then revenue else 0 end) as e_revenue,
    max(case when price_group = 'e' then cans else 0 end) as e_cans,
    max(case when price_group = 'f' then payers else 0 end) as f_payers,
    max(case when price_group = 'f' then txs else 0 end) as f_txs,
    max(case when price_group = 'f' then revenue else 0 end) as f_revenue,
    max(case when price_group = 'f' then cans else 0 end) as f_cans
from agg1
group by 1,2