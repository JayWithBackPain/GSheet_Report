with params as (
    select
        DATEADD(month, -4, DATE_TRUNC('month', CURRENT_DATE))::DATE as start_date,
                current_date as end_date
),
     daily_agg as (
         select
             date_trunc('day',gt.datecreated)::date as dt,
             sum(amountbars) as bars,
             sum(reserved_int_4) as likes,
             sum(case when itemtype = 'GIFT' then reserved_int_4 else 0 end) as gift_likes,
             sum(case when itemtype = 'GOODIE' and costtype = 'BARS' then reserved_int_4 else 0 end) as bar_tip,
             sum(case when itemtype = 'GOODIE' and costtype = 'PEARLS' then reserved_int_4 else 0 end) as pearl_tip
         from goodie_transaction gt
                  left join goodie_v2 g on gt.goodieid = g.id
                  cross join params p
         where gt.datecreated >= p.start_date - 30
           and gt.datecreated < p.end_date
           and touserid not in (60774865,60080959)
           and status = 'DELIVERED'
         group by 1
     ),
     daily_metric as (
         select
             dt,
             bars,
             likes,
             gift_likes,
             bar_tip,
             pearl_tip,
             likes / nullif(bars,0) as likes_per_bar,
             sum(likes) over (order by dt rows between 15 preceding and current row )
                / nullif(sum(bars) over (order by dt rows between 15 preceding and current row ),0) as lpb_16d,
             sum(likes) over (order by dt rows between 29 preceding and current row )
                / nullif(sum(bars) over (order by dt rows between 29 preceding and current row ),0) as lpb_30d
         from daily_agg
     )

select
    dt,
    'global' as region,
    likes,
    gift_likes,
    bar_tip,
    pearl_tip,
    likes_per_bar as lpb,
    lpb_16d,
    lpb_30d
from daily_metric