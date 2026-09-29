with broadcast as (
    select
        date_trunc('day',date_created) as dt,
        user_id as userid,
        case when partner > 0 then true else false end as is_partner,
        sum(length)::float/3600 as duration_h
    from archivedbroadcasts
    where date_created >= DATE_TRUNC('month', DATEADD(month, -1, CURRENT_DATE))
    group by 1,2,3
),
     mysource as (
         select
             date_trunc('month',day) as dt,
             da.userid,
             case when ud.locale in ('en','es','me') then ud.locale else 'Others' end as locale,
             case when ud.country in ('US','CA') then true else false end as is_na,
             case when bc.userid is not null then true else false end as is_bcr,
             is_partner,
             case when da.userdays = 0 then true else false end as is_new,
             duration_h
         from dailyactives da
                  left join users_data ud on da.userid = ud.userid
                  left join broadcast bc on da.userid = bc.userid and bc.dt = date_trunc('day',day)
         where da.day >= DATE_TRUNC('month', DATEADD(month, -1, CURRENT_DATE))
     ),
     global_agg as (
         select
             dt,
             'global' as region,
             count(distinct(userid)) as mau,
             count(distinct(case when is_new then userid else null end)) as nru,
             count(distinct(case when is_bcr then userid else null end)) as mab,
             count(distinct(case when is_partner then userid else null end)) as dab_partner,
             sum(duration_h) as bc_hours
         from mysource
         group by 1,2
     ),
     regional_agg as (
         select
             dt,
             locale as region,
             count(distinct(userid)) as mau,
             count(distinct(case when is_new then userid else null end)) as nru,
             count(distinct(case when is_bcr then userid else null end)) as mab,
             count(distinct(case when is_partner then userid else null end)) as dab_partner,
             sum(duration_h) as bc_hours
         from mysource
         group by 1,2
     ),
     na_agg as (
         select
             dt,
             'na' as region,
             count(distinct(userid)) as mau,
             count(distinct(case when is_new then userid else null end)) as nru,
             count(distinct(case when is_bcr then userid else null end)) as mab,
             count(distinct(case when is_partner then userid else null end)) as dab_partner,
             sum(duration_h) as bc_hours
         from mysource
         where is_na
         group by 1,2
     )
select * from global_agg
union all
select * from regional_agg
union all
select * from na_agg