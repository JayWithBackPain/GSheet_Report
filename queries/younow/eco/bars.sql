with params as (
    select
        DATEADD(month, -4, DATE_TRUNC('month', CURRENT_DATE))::DATE as start_date,
                current_date as end_date
),
     d_daily_metric as (
         select
             date_trunc('day', datecreated) as dt,
             sum(case when type in ('BROADCAST_EARNINGS','GUEST_EARNINGS') then totaldiamonds else 0 end) as gift_earning,
             sum(case when type = 'SUBSCRIPTION_EARNINGS' then totaldiamonds else 0 end) as sub_earning,
             sum(totaldiamonds) as total_diamond
         from diamond_transactions cross join params p
         where datecreated >= p.start_date - 30
           and datecreated < p.end_date
           and status = 'COMPLETED'
           and type in ('BROADCAST_EARNINGS','GUEST_EARNINGS','SUBSCRIPTION_EARNINGS')
         group by 1
     ),
     daily_agg as (
         select
             date_trunc('day', st.datecreated)::date as dt,
             sum(st.amountdollars) as ext_revenue,
             sum(st.amountbars) as total_bar_generated,
             sum(case when amountdollars > 0 then amountbars else 0 end) as purchasing_bars,
             sum(case when productid = 148 then amountbars else 0 end) as mission_bars,
             sum(case when productid = 156 then amountbars else 0 end) as rollover_bars,
             sum(case when currency = 'DIAMONDS' then amountbars else 0 end) as diamond_bars,
             sum(case when productid not in (148,156) and currency != 'DIAMONDS' and amountdollars<=0 then amountbars else 0 end) as other_bars
         from store_transaction st
                  left join store_product sp on st.productid = sp.id
                  cross join params p
         where st.datecreated >= p.start_date - 30
           and st.datecreated < p.end_date
           and st.productid not in (154,155)
           and st.status in ('AUTHORIZED', 'COMPLETED')
         group by 1
     ),
     daily_metric as (
         select
             daily_agg.dt,
             ext_revenue,
             total_bar_generated,
             purchasing_bars,
             mission_bars,
             rollover_bars,
             diamond_bars,
             other_bars,
             gift_earning,
             sub_earning,
             total_diamond,
             total_bar_generated / nullif(ext_revenue, 0) as bar_per_dollar,
             sum(total_bar_generated) over (order by daily_agg.dt rows between 15 preceding and current row)
                 / nullif(sum(ext_revenue) over (order by daily_agg.dt rows between 15 preceding and current row), 0) as rolling_16d_bar_per_dollar,
             sum(total_bar_generated) over (order by daily_agg.dt rows between 29 preceding and current row)
                 / nullif(sum(ext_revenue) over (order by daily_agg.dt rows between 29 preceding and current row), 0) as rolling_30d_bar_per_dollar,
             sum(total_diamond) over (order by daily_agg.dt rows between 15 preceding and current row)
                / nullif(sum(total_bar_generated) over (order by dm.dt rows between 15 preceding and current row ),0) as rolling_16d_diamond_per_bar,
             sum(total_diamond) over (order by daily_agg.dt rows between 29 preceding and current row)
                 / nullif(sum(total_bar_generated) over (order by dm.dt rows between 29 preceding and current row ),0) as rolling_30d_diamond_per_bar
         from daily_agg
                  left join d_daily_metric dm on dm.dt = daily_agg.dt
     )
select
    dt,
    'global' as region,
    ext_revenue,
    total_bar_generated,
    purchasing_bars,
    mission_bars,
    rollover_bars,
    diamond_bars,
    other_bars,
    bar_per_dollar,
    rolling_16d_bar_per_dollar as bpd_16d,
    rolling_30d_bar_per_dollar as bpd_30d,
    rolling_16d_diamond_per_bar as dpb_16d,
    rolling_30d_diamond_per_bar as dpb_30d,
    gift_earning,
    sub_earning,
    total_diamond
from daily_metric;