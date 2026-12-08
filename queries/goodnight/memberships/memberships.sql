select
    dt,
    'global' as region,
    sum(case when membership_type = 'VIP' then active_memberships else 0 end) as vip_active,
    sum(case when membership_type = 'Premium' then active_memberships else 0 end) as premium_active,
    sum(case when membership_type = 'VIP' then new_memberships else 0 end) as vip_new,
    sum(case when membership_type = 'VIP' then newbie_memberships else 0 end) as vip_newbies,
    sum(case when membership_type = 'Premium' then new_memberships else 0 end) as premium_new,
    sum(case when membership_type = 'Premium' then newbie_memberships else 0 end) as premium_newbies,
    sum(case when membership_type = 'VIP' then expired_memberships else 0 end) as vip_expired,
    sum(case when membership_type = 'Premium' then expired_memberships else 0 end) as premium_expired,

    sum(case when membership_type = 'VIP' then reactivated_memberships else 0 end) as vip_reactived,
    sum(case when membership_type = 'Premium' then reactivated_memberships else 0 end) as premium_reactived,
    sum(case when membership_type = 'VIP' then reactivated_within_3d else 0 end) as vip_reac_3d,
    sum(case when membership_type = 'Premium' then reactivated_within_3d else 0 end) as premium_reac_3d,
    sum(case when membership_type = 'VIP' then reactivated_within_7d else 0 end) as vip_reac_7d,
    sum(case when membership_type = 'Premium' then reactivated_within_7d else 0 end) as premium_reac_7d,
    sum(case when membership_type = 'VIP' then reactivated_within_30d else 0 end) as vip_reac_30d,
    sum(case when membership_type = 'Premium' then reactivated_within_30d else 0 end) as premium_reac_30d,

    sum(case when membership_type = 'VIP' then new_memberships else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'VIP' then active_memberships else 0 end), 0) as vip_new_ratio,

    sum(case when membership_type = 'Premium' then new_memberships else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'Premium' then active_memberships else 0 end), 0) as premium_new_ratio,

    sum(case when membership_type = 'VIP' then expired_memberships else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'VIP' then active_memberships else 0 end), 0) as vip_expired_ratio,

    sum(case when membership_type = 'Premium' then expired_memberships else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'Premium' then active_memberships else 0 end), 0) as premium_expired_ratio,

    sum(case when membership_type = 'VIP' then reactivated_memberships else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'VIP' then active_memberships else 0 end), 0) as vip_reactived_ratio,

    sum(case when membership_type = 'Premium' then reactivated_memberships else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'Premium' then active_memberships else 0 end), 0) as premium_reactived_ratio,

    sum(case when membership_type = 'VIP' then reactivated_memberships else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'VIP' then expired_memberships else 0 end), 0) as vip_reactived_to_expired,

    sum(case when membership_type = 'Premium' then reactivated_memberships else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'Premium' then expired_memberships else 0 end), 0) as premium_reactived_to_expired,

    sum(case when membership_type = 'VIP' then reactivated_within_3d else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'VIP' then expired_memberships else 0 end), 0) as vip_3d_reactived_to_expired,

    sum(case when membership_type = 'Premium' then reactivated_within_3d else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'Premium' then expired_memberships else 0 end), 0) as premium_3d_reactived_to_expired,

    sum(case when membership_type = 'VIP' then reactivated_within_7d else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'VIP' then expired_memberships else 0 end), 0) as vip_7d_reactived_to_expired,

    sum(case when membership_type = 'Premium' then reactivated_within_7d else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'Premium' then expired_memberships else 0 end), 0) as premium_7d_reactived_to_expired,

    sum(case when membership_type = 'VIP' then reactivated_within_30d else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'VIP' then expired_memberships else 0 end), 0) as vip_30d_reactived_to_expired,

    sum(case when membership_type = 'Premium' then reactivated_within_30d else 0 end)::decimal(18,2) /
    nullif(sum(case when membership_type = 'Premium' then expired_memberships else 0 end), 0) as premium_30d_reactived_to_expired

from datamart.daily_membership_metrics
where dt >= DATEADD(month, -3, DATE_TRUNC('month', CURRENT_DATE))::DATE
  and dt < current_date
  and membership_type != 'Others'
group by 1,2;