with mysource as (
    select
        date_trunc('day',purchased_at) as dt,
        platform,
        count(distinct user_id) as payers,
        count(distinct transaction_id) as transactions,
        sum(usd_price) as revenue
    from fact.can_purchase
    where purchased_at >= DATEADD(month, -3, DATE_TRUNC('month', CURRENT_DATE))::DATE
group by 1,2
    )
select
    dt,
    'global' as region,
    max(case when platform = 'NewebPayPayment' then payers else 0 end) as web_payers,
    max(case when platform = 'NewebPayPayment' then transactions else 0 end) as web_transactions,
    max(case when platform = 'NewebPayPayment' then revenue else 0 end) as web_revenue,
    max(case when platform = 'StripePayment' then payers else 0 end) as stripe_payers,
    max(case when platform = 'StripePayment' then transactions else 0 end) as stripe_transactions,
    max(case when platform = 'StripePayment' then revenue else 0 end) as stripe_revenue,
    max(case when platform = 'IOS' then payers else 0 end) as IOS_payers,
    max(case when platform = 'IOS' then transactions else 0 end) as IOS_transactions,
    max(case when platform = 'IOS' then revenue else 0 end) as IOS_revenue,
    max(case when platform = 'Android' then payers else 0 end) as AOS_payers,
    max(case when platform = 'Android' then transactions else 0 end) as AOS_transactions,
    max(case when platform = 'Android' then revenue else 0 end) as AOS_revenue
from mysource
group by 1,2