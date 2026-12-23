with params as (
    select current_date - 5 as start_date
    ),
    base as (
        select
            date_trunc('day',timestamp_tw) as dt,
            case when ppu.country_code in ('TW','HK','KR','JP','TH','US') then ppu.country_code else 'ROW' end as region,
            sum(case when can_property in ('purchase','purchase_bonus') then cans else 0 end) as purchase_gain,
            sum(case when can_property in ('dealer_add') then cans else 0 end) as best_gain,
            sum(case when can_property not like '%game%' and can_property not like '%purchase%' and can_property != 'dealer_add' and flow_type = 1 then cans else 0 end) as others_gain,
            sum(case when can_property = 'gift_spend' then cans else 0 end) as gift_spend,
            sum(case when category not in (30,88,89,95,96,128,129,134,135,136,137) and flow_type = -1 then cans else 0 end) as others_spend,
            sum(case when category = 128 then cans else 0 end) - sum(case when category = 129 then cans else 0 end) as sdd_spend,
            sum(case when category = 136 then cans else 0 end) - sum(case when category = 137 then cans else 0 end) as meow_spend,
            sum(case when category = 88 then cans else 0 end) - sum(case when category = 89 then cans else 0 end) as dt_spend,
            sum(case when category = 134 then cans else 0 end) - sum(case when category = 135 then cans else 0 end) as slot_spend,
            sum(case when category = 95 then cans else 0 end) - sum(case when category = 96 then cans else 0 end) as rou_spend
        from fact.can_usage cu
            left join prod_pg_users ppu
        on cu.user_id = ppu.id
        where cu.timestamp_tw >= (select start_date from params)
          and cu.timestamp_tw < current_Date
        group by 1,2
    ),
    all_regions as (
        select * from base
        union all
        select dt,'global' as region,sum(purchase_gain),sum(best_gain),sum(others_gain),sum(gift_spend),sum(others_spend),sum(sdd_spend),sum(meow_spend),sum(dt_spend),sum(slot_spend),sum(rou_spend)
        from base
        group by 1,2
    )

select * from all_regions;