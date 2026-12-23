select
    dt,
    'global' as region,
    sum(gross_revenue) as revenue
from admob_revenue
where dt >= current_date - 5
group by 1,2