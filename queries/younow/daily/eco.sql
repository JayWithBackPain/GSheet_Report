with params as (
    select
        current_date - 7 as start_date,
                current_date as end_date
),
     daily_agg as (
         select
             date_trunc('day', st.datecreated)::date as dt,
             sum(st.amountdollars) as ext_revenue,
             sum(st.amountbars) as total_bar_generated
         from store_transaction st
                  left join store_product sp
                            on st.productid = sp.id
                  cross join params p
         where st.datecreated >= p.start_date - 30
           and st.datecreated < p.end_date
           and sp.name not in ('Games Free Bars Reward', 'Games Paid Bars Reward')
           and st.status in ('AUTHORIZED', 'COMPLETED')
         group by 1
     ),
     daily_metric as (
         select
             dt,
             ext_revenue,
             total_bar_generated,
             total_bar_generated / nullif(ext_revenue, 0) as bar_per_dollar,
             sum(total_bar_generated) over (order by dt rows between 2 preceding and current row)
                 / nullif(sum(ext_revenue) over (order by dt rows between 2 preceding and current row), 0) as rolling_3d_bar_per_dollar,
             sum(total_bar_generated) over (order by dt rows between 15 preceding and current row)
                 / nullif(sum(ext_revenue) over (order by dt rows between 15 preceding and current row), 0) as rolling_16d_bar_per_dollar,
             sum(total_bar_generated) over (order by dt rows between 29 preceding and current row)
                 / nullif(sum(ext_revenue) over (order by dt rows between 29 preceding and current row), 0) as rolling_30d_bar_per_dollar
         from daily_agg
     )
select
    dt,
    'global' as region,
    rolling_3d_bar_per_dollar as bpd_3d,
    rolling_16d_bar_per_dollar as bpd_16d,
    rolling_30d_bar_per_dollar as bpd_30d
from daily_metric;