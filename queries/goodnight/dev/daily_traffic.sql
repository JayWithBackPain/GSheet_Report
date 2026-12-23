with params as (
    --select current_date - 5 as start_dt
    select '2025-01-01'::date as start_dt
),

-- 1) 底表：多往前抓 31 天
--    - Churned 要從 30 天前的最後上線日投射到報表區間
--    - Retaining 要看得到上一次上線日
     base as (
         select
             dt,
             user_id,
             case when country_code in ('TW','HK','KR','JP','TH','US')
                      then country_code else 'ROW' end   as region,
             day_index,                                    -- 假設：註冊當天 = 0
             audience_dim is not null                as is_live_user,
             matching_dim is not null                as is_matching_user
         from datamart.daily_user_activities dua
         where dt >= (select dateadd(day, -31, start_dt)::date from params)
           and dt < current_date
     ),

-- 資料最後一天：避免今天資料還沒進來，就把所有人投射成 sleeping / churned
     data_end as (
         select max(dt) as end_dt from base
     ),

-- 2) 每個人每天的上一次 / 下一次上線日
     events as (
         select
             b.*,
             lag(dt)  over (partition by user_id order by dt) as prev_active_dt,
             lead(dt) over (partition by user_id order by dt) as next_active_dt
         from base b
     ),

-- 3) 當天活躍：New → Retaining → Resurrected（三者加總 = DAU）
     active as (
         select
             dt,
             region,
             user_id,
             is_live_user,
             is_matching_user,
             case when day_index = 0 then true else false end as is_nru,
             case
                 when day_index < 30                               then 'new'
                 when datediff(day, prev_active_dt, dt) <= 7       then 'retaining'
                 else 'resurrected'   -- 距上次上線 > 7 天，或回溯期內找不到上次上線
                 end as retain_state
         from events
         where dt >= (select start_dt from params)
     ),

-- 4) 不活躍投射：最後上線日 D 之後
--    Sleeping：D+1 ~ D+7 都沒上線 → 記在 D+7
--    Churned ：D+1 ~ D+30 都沒上線 → 記在 D+30
     inactive as (
         select dateadd(day, 7, dt)::date as dt, region, user_id, 'sleeping' as inactive_state
         from events
         where next_active_dt is null or datediff(day, dt, next_active_dt) > 7

         union all

         select dateadd(day, 30, dt)::date as dt, region, user_id, 'churned' as inactive_state
         from events
         where next_active_dt is null or datediff(day, dt, next_active_dt) > 30
     ),

     inactive_in_range as (
         select i.*
         from inactive i
         where i.dt >= (select start_dt from params)
           and i.dt <= (select end_dt from data_end)
     ),

-- 5) 活躍與不活躍合成一張長表，再複製一份 global
     facts as (
         select dt, region, user_id, true  as is_active, is_live_user, is_matching_user,is_nru,
                retain_state, null::varchar(16) as inactive_state
         from active
         union all
         select dt, region, user_id, false as is_active, false, false,
                false,null::varchar(16), inactive_state
         from inactive_in_range
     ),

     facts_all as (
         select dt, region,   user_id, is_active, is_live_user, is_matching_user,is_nru, retain_state, inactive_state from facts
         union all
         select dt, 'global', user_id, is_active, is_live_user, is_matching_user,is_nru, retain_state, inactive_state from facts
     )

select
    dt,
    region,

    -- DAU
    count(distinct case when is_active                          then user_id end) as dau,

    -- By Feature
    count(distinct case when is_active and is_live_user         then user_id end) as live_dau,
    count(distinct case when is_active and is_matching_user     then user_id end) as matching_dau,

    -- By Retaining
    count(distinct case when is_nru then user_id end) as nru,
    count(distinct case when retain_state = 'new'               then user_id end) as dau_new,
    count(distinct case when retain_state = 'retaining'         then user_id end) as dau_retaining,
    count(distinct case when retain_state = 'resurrected'       then user_id end) as dau_resurrected,

    -- Churning
    count(distinct case when inactive_state = 'sleeping'        then user_id end) as sleeping,
    count(distinct case when inactive_state = 'churned'         then user_id end) as churned
from facts_all
group by dt, region
order by dt desc, region;