with mysource as (
    select date_trunc('month',st.datecreated) as mt,
           st.userid,
           case when ud.locale in ('en','es','me') then ud.locale else 'Others' end as locale,
           case when ud.country in ('US','CA') then true else false end as is_na,
           sum(total_amountdollars) as int_revenue
    from
        (
            (select coalesce(-totaldiamonds,0)/10000+amountdollars as total_amountdollars,
                    st.userid,
                    st.datecreated,
                    st.status
             from public.store_transaction st left join public.diamond_transactions dt on st.exttransactionid = dt.exttransactionid and (dt.status = 'COMPLETED' or dt.status = 'AUTHORIZED')
             where st.exttransactionid like 'diamond%'
               and amountdollars <= 0
            )
            union all
            (
                select -totaldiamonds/10000 as total_amountdollars,
                       userid,
                       datecreated,
                       status
                from public.diamond_transactions_est
                where type = 'BUY_GIFT_SUBSCRIPTION'
            )
        ) st
            join public.users_data ud on st.userid = ud.userid
    where st.datecreated>=DATE_TRUNC('month', DATEADD(month, -1, CURRENT_DATE))
      and st.datecreated < current_date
      and status in ('AUTHORIZED','COMPLETED')
      and terminated = 0
--and amountdollars > 0
    group by 1,2,3,4
),
     global_agg as (
         select
             mt as dt,
             'global' as region,
             sum(int_revenue) as int_rev
         from mysource
         group by 1,2
     ),
     regional_agg as (
         select
             mt as dt,
             locale as region,
             sum(int_revenue) as int_rev
         from mysource
         group by 1,2
     ),
     na_agg as (
         select
             mt as dt,
             'na' as region,
             sum(int_revenue) as int_rev
         from mysource
         where is_na
         group by 1,2
     )

select * from global_agg
union all
select * from regional_agg
union all
select * from na_agg