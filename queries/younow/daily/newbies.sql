with params as (
    select
        '2026-11-01'::date as start_at,
                current_date       as end_at
),

-- 1) 新用戶：每人一列
     newbies as (
         select
             userid,
             date_trunc('day', datecreated)::date                                as dt,
             case when locale in ('en','es','me') then locale else 'Others' end  as locale,
             country in ('US','CA')                                              as is_na
         from users_data
         where datecreated >= (select start_at from params)
           and datecreated <  (select end_at   from params)
     ),

-- 2) D0 觀看秒數（註冊當天）
     te as (
         select
             te.userid,
             sum(case when te.field3 not in (1, 2) and te.field3 is not null then te.points else 0 end) as view_time
         from trackevents te
                  inner join newbies n
                             on te.userid = n.userid
                                 and date_trunc('day', te.dateday)::date = n.dt
where te.event = 'VIEWER_WATCHTIME'
  and te.dateday >= (select start_at from params)
  and te.dateday <  (select end_at   from params)
group by 1
    ),

-- 3) D0 付費金額（註冊當天）
    purchase as (
select
    st.userid,
    sum(st.amountdollars) as revenue
from store_transaction st
    inner join newbies n
on st.userid = n.userid
    and date_trunc('day', st.datecreated)::date = n.dt
where st.datecreated >= (select start_at from params)
  and st.datecreated <  (select end_at   from params)
  and st.amountdollars > 0
  and st.status in ('AUTHORIZED', 'COMPLETED')
group by 1
    ),

    agg_base as (
select
    n.dt,
    n.userid,
    n.locale,
    n.is_na,
    coalesce(te.view_time, 0) as view_seconds,
    coalesce(p.revenue, 0)    as revenue
from newbies n
    left join te         on n.userid = te.userid
    left join purchase p on n.userid = p.userid
    ),

    all_regions as (
select dt, userid, locale   as region, view_seconds, revenue from agg_base
union all
select dt, userid, 'na'     as region, view_seconds, revenue from agg_base where is_na
union all
select dt, userid, 'global' as region, view_seconds, revenue from agg_base
    )

-- all_regions 每個 region 內一人一列，不需要 count(distinct)
select
    dt::date,
    -- union 字面值會讓 region 變成 CHAR(n)（右補空白），lib/pq 會以 []byte 回傳，
    -- gsheet.ExtractValue 斷言 string 失敗就整列對不到 → 強制轉成 varchar 並去空白
    trim(region)::varchar                                           as region,
    avg(view_seconds::decimal(38,2))/60                                               as vt_avg,
    median(view_seconds::decimal(38,2))/60                                            as vt_median,
    sum(case when revenue > 0 then 1 else 0 end)::float / count(*)  as d0_pay_rate
from all_regions
group by 1, 2
order by 1 desc, 2;