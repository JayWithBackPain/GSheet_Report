with params as (
    select
                current_date-7 as date_start,
                current_date as date_end
),

     bars_gain as (
         select
             date_trunc('day',datecreated) as dt,
             sum(case when productid in (154,155) then amountbars else 0 end) as game_win,
             sum(case when productid not in (154,155) then amountbars else 0 end) as bars_gain
         from store_transaction
         where datecreated >= (select date_start from params)
           and datecreated < (select date_end from params) + 1
           and status in ('AUTHORIZED', 'COMPLETED')
           AND userid NOT IN (60774865, 60080959)
           AND productid <> 50
           AND amountbars > 0
         group by 1
     ),

     bars_spend as (
         select
             date_trunc('day',gt.datecreated) as dt,
             sum(case when goodieid in (2097,1590,1065) then amountbars else 0 end) as game_bet,
             sum(case when goodieid not in (2097,1590,1065) then amountbars else 0 end) as bar_consume
         from goodie_transaction gt
         where datecreated >= (select date_start from params)
           and datecreated < (select date_end from params) + 1
           AND status = 'DELIVERED'
           AND objecttype <> 'SPIN_FREE'
         group by 1
     )
select
    coalesce(bg.dt,bs.dt) as dt,
    'global' as region,
    game_win,
    bars_gain,
    game_bet,
    bar_consume,
    game_bet+bar_consume-game_win-bars_gain as bar_burned,
    game_bet-game_win as game_burned,
    bar_consume-bars_gain as other_burned
from bars_gain bg
         left join bars_spend bs on bg.dt = bs.dt
order by 1