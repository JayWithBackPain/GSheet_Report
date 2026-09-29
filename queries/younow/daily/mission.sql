SELECT
    DATE_TRUNC('day', p.completedAt) AS dt,
    'global' as region,
       SUM( CASE
                WHEN p.claimedAt IS NOT NULL and m.type = 'BUY_BARS' THEN JSON_EXTRACT_PATH_TEXT( JSON_EXTRACT_ARRAY_ELEMENT_TEXT(m.rewards, 0), 'value' )::BIGINT
                ELSE 0
           END ) AS buy_bar,
           SUM( CASE
                WHEN p.claimedAt IS NOT NULL and m.type = 'SEND_SPECIFIC_GIFT' THEN JSON_EXTRACT_PATH_TEXT( JSON_EXTRACT_ARRAY_ELEMENT_TEXT(m.rewards, 0), 'value' )::BIGINT
                ELSE 0
           END ) AS send_gift
FROM userMissions_progress_archived p
    JOIN userMissions m ON m.id = p.missionId
WHERE p.completedAt >= current_date - 7
  AND p.completedAt < current_date
  AND m.type IN ('BUY_BARS','SEND_SPECIFIC_GIFT')
  AND m.rewards ILIKE '%bars%'
GROUP BY 1,2
