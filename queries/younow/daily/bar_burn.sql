with params as (
    select
        current_Date - 7 as date_start,
                current_date as date_end
),

     bars_gain as (
         select
             date_trunc('day',datecreated) as dt,
             sum(case when productid in (154,155) then amountbars else 0 end) as game_win,
             sum(case when productid not in (154,155) and amountdollars = 0 then amountbars else 0 end) as free_bars_gain,
             sum(case when productid not in (154,155) and amountdollars > 0 then amountbars else 0 end) as ext_bars_gain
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
             sum(case when goodieid not in (2097,1590,1065) and reserved_int_4 > 0 then amountbars else 0 end) as gift_consume,
             sum(case when goodieid not in (2097,1590,1065) and reserved_int_4 = 0 then amountbars else 0 end) as bar_consume
         from goodie_transaction gt
         where datecreated >= (select date_start from params)
           and datecreated < (select date_end from params) + 1
           AND status = 'DELIVERED'
           AND objecttype <> 'SPIN_FREE'
         group by 1
     ),
     bs_in_st as (
         select
             date_trunc('day', st.datecreated) as dt,
             sum(-1 * amountbars) as total_bars
         from store_transaction st
                  left join store_product sp on st.productid = sp.id
         where st.datecreated >= (select date_start from params)
           and st.productid <> 50
           and st.status in ('AUTHORIZED','COMPLETED')
           and st.productid in (164,165)
           and st.amountbars < 0
         group by 1
     )
select
    coalesce(bg.dt,bs.dt) as dt,
    'global' as region,
    game_win,
    free_bars_gain,
    ext_bars_gain,
    game_bet,
    gift_consume,
    bar_consume
        +coalesce(bs_in_st.total_bars,0) as bar_consume,
    gift_consume
        +coalesce(game_bet,0)
        +coalesce(bar_consume,0)
        +coalesce(bs_in_st.total_bars,0)
        -coalesce(ext_bars_gain,0)
        -coalesce(game_win,0)
        -coalesce(free_bars_gain,0) as bar_burned,
    coalesce(game_bet,0)-coalesce(game_win,0) as game_burned,
    coalesce(bs_in_st.total_bars,0)
        +coalesce(gift_consume,0)
        +coalesce(bar_consume,0)
        -coalesce(free_bars_gain,0)
        -coalesce(ext_bars_gain,0) as other_burned
from bars_gain bg
         left join bars_spend bs on bg.dt = bs.dt
         left join bs_in_st on bg.dt = bs_in_st.dt
order by 1