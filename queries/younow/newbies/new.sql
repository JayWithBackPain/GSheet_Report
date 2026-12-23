with rev_base as (
    select
        date_trunc('day', st.datecreated) as dt,
        st.userid as userid,
        sum(amountdollars) as ext_revenue
    from store_transaction st left join users_data ud on st.userid = ud.userid
    where st.datecreated >= '2026-10-01'--current_date - 6
      and st.status in ('AUTHORIZED','COMPLETED')
      and terminated = 0
    group by 1,2
),

     daily as (
         select
             date_trunc('day', da.day)::date as dt,
             case
                 when userdays is null  then 'unknown'
                 when userdays < 30     then 'new'
                 when userdays < 180    then 'e1m'
                 when userdays < 365    then 'e6m'
                 when userdays < 1095   then 'e1y'
                 --when userdays < 1825   then 'e3y'
                 else 'e3y' end         as age_group,
             count(distinct da.userid)  as dau,
             sum(rev_base.ext_revenue) as revenue
         from dailyactives da
                  left join rev_base on da.userid = rev_base.userid and da.day = rev_base.dt
         where da.day >= '2026-10-01' --current_date - 5
           and da.day <  current_date
         group by 1, 2
     )
select
    dt,
    'global' as region,
    sum(case when age_group = 'new' then dau else 0 end) as new_dau,
    sum(case when age_group = 'e1m' then dau else 0 end) as e1m_dau,
    sum(case when age_group = 'e6m' then dau else 0 end) as e6m_dau,
    sum(case when age_group = 'e1y' then dau else 0 end) as e1y_dau,
    sum(case when age_group = 'e3y' then dau else 0 end) as e3y_dau,
    --sum(case when age_group = 'e5y' then dau else 0 end) as e5y_dau,
    sum(case when age_group = 'new' then revenue else 0 end) as new_revenue,
    sum(case when age_group = 'e1m' then revenue else 0 end) as e1m_revenue,
    sum(case when age_group = 'e6m' then revenue else 0 end) as e6m_revenue,
    sum(case when age_group = 'e1y' then revenue else 0 end) as e1y_revenue,
    sum(case when age_group = 'e3y' then revenue else 0 end) as e3y_revenue
    --sum(case when age_group = 'e5y' then revenue else 0 end) as e5y_revenue
from daily
group by 1,2
order by 1;