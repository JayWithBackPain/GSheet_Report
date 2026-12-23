with params as (
    select
        current_date - 5 as start_dt,
                current_date    as end_dt     -- 不含
),

-- =========================================================
-- 1) 主播端：一列 = 一場直播
-- =========================================================
     sessions as (
         select
             date_trunc('day', s.start_time)::date                       as dt,
             case when ppu.country_code in ('TW','HK','KR','JP','TH','US')
                      then ppu.country_code else 'ROW' end                   as region,
             s.user_id,
             s.rh_id,
             s.is_video,
             s.duration,
             s.catnips,
             s.can_cost
         from fact.streaming s
                  left join prod_pg_users ppu on s.user_id = ppu.id
         where s.start_time >= (select start_dt from params)
           and s.start_time <  (select end_dt   from params)
     ),

-- 在原始列就複製一份 global，distinct 指標才會正確
     sessions_all as (
         select dt, region,   user_id, rh_id, is_video, duration, catnips, can_cost from sessions
         union all
         select dt, 'global', user_id, rh_id, is_video, duration, catnips, can_cost from sessions
     ),

-- 每位主播每天的總開播時長（DAS over 30 以「當天累計」判斷）

     streamers as (
         select
             s.dt,
             s.region,
             count(distinct case when s.is_video     then s.user_id end) as video_das,
             count(distinct case when not s.is_video then s.user_id end) as voice_das,
             count(case when is_video     and duration >= 1800 then 1 end) as video_das_over30,
             count(case when not is_video and duration >= 1800 then 1 end) as voice_das_over30,
             count(distinct case when s.is_video     then s.rh_id   end) as video_rooms,
             count(distinct case when not s.is_video then s.rh_id   end) as voice_rooms,
             sum(case when s.is_video     then s.catnips  else 0 end)    as video_catnips,
             sum(case when not s.is_video then s.catnips  else 0 end)    as voice_catnips,
             sum(case when s.is_video     then s.can_cost else 0 end)    as video_cans,
             sum(case when not s.is_video then s.can_cost else 0 end)    as voice_cans
         from sessions_all s
         group by 1, 2
     ),


-- =========================================================
-- 2) 觀眾端：一次造訪 = 一位觀眾 × 一個房間
-- =========================================================
     visits as (
         select
             date_trunc('day', sa.first_join_at)::date                   as dt,
             case when ppu.country_code in ('TW','HK','KR','JP','TH','US')
                      then ppu.country_code else 'ROW' end                   as region,     -- 依主播的地區
             sa.user_id::varchar || '-' || sa.room_id::varchar           as visit_key,  -- 加分隔符，避免 12|345 與 123|45 撞號
             sa.is_video,
             sa.can_cost
         from fact.streaming_audience sa
                  left join prod_pg_users ppu on sa.streamer_id = ppu.id
         where sa.first_join_at >= (select start_dt from params)
           and sa.first_join_at <  (select end_dt   from params)
     ),

     visits_all as (
         select dt, region,   visit_key, is_video, can_cost from visits
         union all
         select dt, 'global', visit_key, is_video, can_cost from visits
     ),

     aud as (
         select
             dt,
             region,
             count(distinct case when is_video                      then visit_key end) as video_visits,
             count(distinct case when not is_video                  then visit_key end) as voice_visits,
             count(distinct case when is_video     and can_cost > 0 then visit_key end) as video_gift_visits,
             count(distinct case when not is_video and can_cost > 0 then visit_key end) as voice_gift_visits
         from visits_all
         group by 1, 2
     ),

-- =========================================================
-- 3) 合併：full outer join，只有觀眾或只有主播的日期也不會掉
-- =========================================================
     base as (
         select
             coalesce(st.dt, a.dt)                     as dt,
             coalesce(st.region, a.region)             as region,
             coalesce(st.video_das, 0)                 as video_das,
             coalesce(st.voice_das, 0)                 as voice_das,
             coalesce(st.video_das_over30, 0)           as video_das_over30,
             coalesce(st.voice_das_over30, 0)           as voice_das_over30,
             coalesce(st.video_rooms, 0)               as video_rooms,
             coalesce(st.voice_rooms, 0)               as voice_rooms,
             coalesce(st.video_catnips, 0)             as video_catnips,
             coalesce(st.voice_catnips, 0)             as voice_catnips,
             coalesce(st.video_cans, 0)                as video_cans,
             coalesce(st.voice_cans, 0)                as voice_cans,
             coalesce(a.video_visits, 0)               as video_visits,
             coalesce(a.voice_visits, 0)               as voice_visits,
             coalesce(a.video_gift_visits, 0)          as video_gift_visits,
             coalesce(a.voice_gift_visits, 0)          as voice_gift_visits
         from streamers st
                  full outer join aud a
                                  on a.dt = st.dt and a.region = st.region
     )

select
    dt,
    region,
    video_das,
    voice_das,
    video_das_over30,
    voice_das_over30,
    video_catnips,
    voice_catnips,
    video_cans,
    voice_cans,
    video_visits::float      / nullif(video_rooms, 0)   as video_visits_per_room,
    voice_visits::float      / nullif(voice_rooms, 0)   as voice_visits_per_room,
    video_gift_visits::float / nullif(video_rooms, 0)   as video_gift_visits_per_room,
    voice_gift_visits::float / nullif(voice_rooms, 0)   as voice_gift_visits_per_room,
    video_gift_visits::float / nullif(video_visits, 0)  as video_gift_conversion,
    voice_gift_visits::float / nullif(voice_visits, 0)  as voice_gift_conversion
from base
order by dt desc, region;