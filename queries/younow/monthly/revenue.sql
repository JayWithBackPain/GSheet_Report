with mysource as (
    select
        date_trunc('month',st.datecreated) as mt,
        st.userid as userid,
        case when st.storename like '%GOOGLE%' then 'aos'
             when st.storename like '%APPLE%' then 'ios'
             else 'web' end as storename,
        case when ud.locale in ('en','es','me') then ud.locale else 'Others' end as locale,
        case when ud.country in ('US','CA') then true else false end as is_na,
        case when sp.type in ('SUBSCRIPTION','SUBSCRIPTION_RENEWAL') then true else false end as is_sub,
        sum(amountdollars) as ext_revenue
    from store_transaction st
             left join public.users_data ud on st.userid = ud.userid
             left join store_product sp on st.productid = sp.id
    where st.datecreated >= DATE_TRUNC('month', DATEADD(month, -1, CURRENT_DATE))
      and status in ('AUTHORIZED','COMPLETED')
      and terminated = 0
      and amountdollars > 0
    group by 1,2,3,4,5,6
),
     global_agg as (
         select
             mt as dt,
             'global' as region,
             sum(ext_revenue) as revenue,
             sum(case when is_sub then ext_revenue else 0 end) as sub_revenue,
             sum(case when not is_sub then ext_revenue else 0 end) as bar_revenue,
             count(distinct(userid)) as payers,
             sum(case when storename = 'ios' then ext_revenue else 0 end) as ios_revenue,
             sum(case when storename = 'aos' then ext_revenue else 0 end) as aos_revenue,
             sum(case when storename = 'web' then ext_revenue else 0 end) as web_revenue
         from mysource
         group by 1,2
     ),
     regional_agg as (
         select
             mt as dt,
             locale,
             sum(ext_revenue) as revenue,
             sum(case when is_sub then ext_revenue else 0 end) as sub_revenue,
             sum(case when not is_sub then ext_revenue else 0 end) as bar_revenue,
             count(distinct(userid)) as payers,
             sum(case when storename = 'ios' then ext_revenue else 0 end) as ios_revenue,
             sum(case when storename = 'aos' then ext_revenue else 0 end) as aos_revenue,
             sum(case when storename = 'web' then ext_revenue else 0 end) as web_revenue
         from mysource
         group by 1,2
     ),
     na_agg as (
         select
             mt as dt,
             'na' as region,
             sum(ext_revenue) as revenue,
             sum(case when is_sub then ext_revenue else 0 end) as sub_revenue,
             sum(case when not is_sub then ext_revenue else 0 end) as bar_revenue,
             count(distinct(userid)) as payers,
             sum(case when storename = 'ios' then ext_revenue else 0 end) as ios_revenue,
             sum(case when storename = 'aos' then ext_revenue else 0 end) as aos_revenue,
             sum(case when storename = 'web' then ext_revenue else 0 end) as web_revenue
         from mysource
         where is_na
         group by 1,2
     )

select * from global_agg
union all
select * from regional_agg
union all
select * from na_agg