-- ── 共用：bars→USD 30 日 rolling 換算率 ──────────────────
with daily_agg as (
    select
        date_trunc('day', st.datecreated) as dt,
        sum(amountdollars) as total_cost,
        sum(amountbars) as total_bars
    from store_transaction st
             left join users_data ud on st.userid = ud.userid
    where st.datecreated >= current_date - 10 - interval '30 days'
    and st.status in ('AUTHORIZED','COMPLETED')
    and st.productid not in (154, 155)
    and ud.terminated = 0
group by 1
    ),
    rolling_ratio as (
select
    dt,
    sum(total_cost) over (order by dt rows between 29 preceding and current row)::float
    / sum(total_bars) over (order by dt rows between 29 preceding and current row) as daily_ratio
from daily_agg
    ),
    eligible_broadcasters AS (
SELECT
    userid,
    min(contract_start) as contract_start
FROM fact_broadcasters_contract_histories
WHERE contract_end > (DATE_TRUNC('month', CURRENT_DATE) + INTERVAL '1 month')
   OR contract_end IS NULL
group by 1
    ),
    bc as (
select
    date_trunc('day',date_aired) as dt,
    count(distinct ab.user_id) as das,
    sum(length)::numeric / 3600 as total_hours,
    sum(total_bars) as total_bars,
    sum(total_unique_viewers) as u_viewers
from archivedbroadcasts ab
    inner join eligible_broadcasters list on ab.user_id = list.userid
where date_aired >= date_trunc('month',current_Date)
  and date_aired >= list.contract_start
group by 1
    )
select
    bc.dt,
    'global' as region,
    bc.das,
    bc.total_hours,
    bc.total_bars * daily_ratio as total_spend,
    bc.u_viewers
from bc left join rolling_ratio on bc.dt = rolling_ratio.dt