with base_data as (
    select
        dt,
        case when country_code in ('TW','KR','JP','TH','US') then country_code else 'Others' end as region,
        count(distinct user_id) as dau,
        count(distinct case when audience_dim.voice.rooms::int > 0 then user_id else null end) as live_voice_dau,
        count(distinct case when audience_dim.video.rooms::int > 0 then user_id else null end) as live_video_dau,
        count(distinct case when matching_dim.voice.attempts::int > 0 then user_id else null end) as voice_match_dau,
        count(distinct case when matching_dim.video.attempts::int > 0 then user_id else null end) as video_match_dau,
        count(distinct case when matching_dim.text.attempts::int > 0 then user_id else null end) as text_match_dau,
        -- pay rate
        count(distinct case when can_purchasing_dim.revenue::float > 0 or sub_purchasing_dim.revenue::float > 0  then user_id else null end) as payers,
        count(distinct case when can_purchasing_dim.revenue::float > 0 then user_id else null end) as can_payers,
        count(distinct case when sub_purchasing_dim.revenue::float > 0  then user_id else null end) as sub_payers,
        count(distinct case when audience_dim is not null then user_id else null end) as live_dau,
        count(distinct case when matching_dim is not null then user_id else null end) as match_dau
    from datamart.daily_user_activities
    where dt >= DATEADD(month, -6, DATE_TRUNC('month', CURRENT_DATE))::DATE
    and dt < current_date
group by 1,2
    )
select
    dt,'global' as region,
    sum(dau) as dau,
    sum(live_voice_dau) as live_voice_dau,
    sum(live_video_dau) as live_video_dau,
    sum(voice_match_dau) as voice_match_dau,
    sum(video_match_dau) as video_match_dau,
    sum(text_match_dau) as text_match_dau,
    sum(payers) as payers,
    sum(can_payers)::decimal(18,2)/nullif(sum(live_dau),0) as can_pay_rate,
    sum(sub_payers)::decimal(18,2)/nullif(sum(match_dau),0) as sub_pay_rate
from base_data group by 1,2

union all

select
    dt,region,
    dau,live_voice_dau,live_video_dau,
    voice_match_dau,video_match_dau,text_match_dau,
    payers,
    can_payers::decimal(18,2)/nullif(live_dau,0) as can_pay_rate,
    sub_payers::decimal(18,2)/nullif(match_dau,0) as sub_pay_rate
from base_data;