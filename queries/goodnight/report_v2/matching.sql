with params as (
    select
        current_date-5 as start_dt,
                current_date                                                as end_dt     -- 不含
),

-- 1) 配對紀錄：一列 = 一次嘗試（帶性別：true = 男、false = 女、NULL = 未知）
     match as (
         select
             date_trunc('day', mr.join_time)::date                       as dt,
             mr.user_id,
             case when ppu.country_code in ('TW','HK','KR','JP','TH','US')
                      then ppu.country_code else 'ROW' end                   as region,
             ppu.gender                                                  as is_male,
             mr.wait_time,
             mr.mate_duration,
             mr.mate_id,
             mr.success
         from fact.match_record mr
                  left join prod_pg_users ppu on mr.user_id = ppu.id
         where mr.join_time >= (select start_dt from params)
           and mr.join_time <  (select end_dt   from params)
           and mr.match_mode = 'voice'
     ),

-- 2) 每人每天（性別比、配對者人數、人均嘗試次數、整體比例用）
     user_day as (
         select
             dt,
             region,
             user_id,
             is_male,
             count(*)                                                                    as attempts,
             count(case when mate_id is not null then 1 end)                             as matcheds,
             count(distinct case when mate_duration > 0                 then mate_id end) as called_mates,
             count(distinct case when mate_duration > 0 and success     then mate_id end) as friend_mates
         from match
         group by 1, 2, 3, 4
     ),

     user_day_all as (
         select dt, region,   user_id, is_male, attempts, matcheds, called_mates, friend_mates from user_day
         union all
         select dt, 'global', user_id, is_male, attempts, matcheds, called_mates, friend_mates from user_day
     ),

-- =========================================================
-- A) 性別比（男 / 女；性別未知者不列入）
-- =========================================================
     gender_ratio as (
         select
             dt,
             region,
             count(case when is_male is true  then 1 end)                                   as male_matchers,
             count(case when is_male is false then 1 end)                                   as female_matchers,
             sum(case when is_male is true  then attempts else 0 end)                       as male_attempts,
             sum(case when is_male is false then attempts else 0 end)                       as female_attempts,
             count(case when is_male is true  then 1 end)::float
            / nullif(count(case when is_male is false then 1 end), 0)                  as matcher_gender_ratio,   -- 男配對者 / 女配對者
             sum(case when is_male is true  then attempts else 0 end)::float
            / nullif(sum(case when is_male is false then attempts else 0 end), 0)      as attempt_gender_ratio    -- 男嘗試次數 / 女嘗試次數
         from user_day_all
         group by 1, 2
     ),

-- =========================================================
-- B) 會員判斷：配對日落在任一會籍區間內（含開始日與到期日）
-- =========================================================
     memberships as (
         select distinct
             user_id,
             date_trunc('day', created_at)::date as start_date,
             date_trunc('day', expired_at)::date as expired_date
         from fact.memberships
         where expired_at >= (select start_dt from params)
     ),

     member_days as (
         select distinct ud.dt, ud.user_id
         from user_day ud
                  join memberships m
                       on m.user_id = ud.user_id
                           and ud.dt between m.start_date and m.expired_date
         where ud.is_male is true
     ),

-- =========================================================
-- C) 使用者層級（男性）：配對者人數、嘗試次數人均 / 中位數、整體比例
-- =========================================================
     male_users as (
         select
             u.dt,
             u.region,
             u.user_id,
             case when md.user_id is not null then 'member' else 'non_member' end as member_type,
             u.attempts,
             u.matcheds,
             u.called_mates,
             u.friend_mates
         from user_day_all u
                  left join member_days md
                            on md.user_id = u.user_id
                                and md.dt      = u.dt
         where u.is_male is true
     ),

     male_users_med as (
         select
             m.*,
             median(attempts) over (partition by dt, region, member_type) as med_attempts
         from male_users m
     ),

     user_agg as (
         select
             dt,
             region,

             -- 會員
             count(case when member_type = 'member' then 1 end)                                   as member_matchers,
             avg(case when member_type = 'member' then attempts::float end)                       as member_avg_attempts,
             max(case when member_type = 'member' then med_attempts    end)                       as member_med_attempts,
             sum(case when member_type = 'member' then matcheds     else 0 end)::float
            / nullif(sum(case when member_type = 'member' then attempts     else 0 end), 0)    as member_matched_rate,
             sum(case when member_type = 'member' then friend_mates else 0 end)::float
            / nullif(sum(case when member_type = 'member' then called_mates else 0 end), 0)    as member_friend_rate,

        -- 非會員
             count(case when member_type = 'non_member' then 1 end)                               as non_member_matchers,
             avg(case when member_type = 'non_member' then attempts::float end)                   as non_member_avg_attempts,
             max(case when member_type = 'non_member' then med_attempts    end)                   as non_member_med_attempts,
             sum(case when member_type = 'non_member' then matcheds     else 0 end)::float
            / nullif(sum(case when member_type = 'non_member' then attempts     else 0 end), 0) as non_member_matched_rate,
             sum(case when member_type = 'non_member' then friend_mates else 0 end)::float
            / nullif(sum(case when member_type = 'non_member' then called_mates else 0 end), 0) as non_member_friend_rate
         from male_users_med
         group by dt, region
     ),

-- =========================================================
-- D) 嘗試層級（男性）：每一次嘗試都是獨立事件
-- =========================================================
     male_attempt_rows as (
         select
             mt.dt,
             mt.region,
             case when md.user_id is not null then 'member' else 'non_member' end as member_type,
             coalesce(mt.wait_time, 0)                                            as wait_sec,
             -- 通話秒數只看「有配對到對象」的嘗試；沒配到 → NULL，不列入平均與中位數
             case when mt.mate_id is not null then coalesce(mt.mate_duration, 0) end as call_sec
         from match mt
                  left join member_days md
                            on md.user_id = mt.user_id
                                and md.dt      = mt.dt
         where mt.is_male is true
     ),

     male_attempt_all as (
         select dt, region,   member_type, wait_sec, call_sec from male_attempt_rows
         union all
         select dt, 'global', member_type, wait_sec, call_sec from male_attempt_rows
     ),

-- 中位數用 window 版本（Redshift 同一層的多個 MEDIAN aggregate 必須排序同一欄）
     male_attempt_med as (
         select
             a.*,
             median(wait_sec) over (partition by dt, region, member_type) as med_wait_sec,
             median(call_sec) over (partition by dt, region, member_type) as med_call_sec
         from male_attempt_all a
     ),

     attempt_agg as (
         select
             dt,
             region,

             -- 會員（每次嘗試）
             avg(case when member_type = 'member' then wait_sec::float end)       as member_avg_wait_sec,
             max(case when member_type = 'member' then med_wait_sec    end)       as member_med_wait_sec,
             avg(case when member_type = 'member' then call_sec::float end)       as member_avg_call_sec,
             max(case when member_type = 'member' then med_call_sec    end)       as member_med_call_sec,

             -- 非會員（每次嘗試）
             avg(case when member_type = 'non_member' then wait_sec::float end)   as non_member_avg_wait_sec,
             max(case when member_type = 'non_member' then med_wait_sec    end)   as non_member_med_wait_sec,
             avg(case when member_type = 'non_member' then call_sec::float end)   as non_member_avg_call_sec,
             max(case when member_type = 'non_member' then med_call_sec    end)   as non_member_med_call_sec
         from male_attempt_med
         group by dt, region
     )

-- =========================================================
-- 最終輸出：以性別比為主表（含所有有配對的日期 × region）
-- =========================================================
select
    g.dt,
    g.region,

    -- 性別比
    g.male_matchers,
    g.female_matchers,
    g.matcher_gender_ratio,
    g.male_attempts,
    g.female_attempts,
    g.attempt_gender_ratio,

    -- 男性會員
    u.member_matchers,
    u.member_avg_attempts,          -- 每人
    u.member_med_attempts,          -- 每人
    a.member_avg_wait_sec,          -- 每次嘗試
    a.member_med_wait_sec,          -- 每次嘗試
    a.member_avg_call_sec,          -- 每次配對成功的通話
    a.member_med_call_sec,          -- 每次配對成功的通話
    u.member_matched_rate,          -- 整體比例
    u.member_friend_rate,           -- 整體比例

    -- 男性非會員
    u.non_member_matchers,
    u.non_member_avg_attempts,
    u.non_member_med_attempts,
    a.non_member_avg_wait_sec,
    a.non_member_med_wait_sec,
    a.non_member_avg_call_sec,
    a.non_member_med_call_sec,
    u.non_member_matched_rate,
    u.non_member_friend_rate
from gender_ratio g
         left join user_agg u
                   on u.dt     = g.dt
                       and u.region = g.region
         left join attempt_agg a
                   on a.dt     = g.dt
                       and a.region = g.region
order by g.dt desc, g.region;