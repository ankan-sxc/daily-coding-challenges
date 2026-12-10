--Date: 02/11/2026
--Intermediate (Q1–Q40)
--Q1. List each transaction with its merchant name and product category for orders above $500.
SELECT
    t.transaction_id,
    COALESCE(m.merchant_name, 'UNKNOWN MERCHANT') AS merchant_name,
    t.product_category,
    t.purchase_value
FROM transactions t
LEFT JOIN (
    SELECT
        merchant_id,
        MIN(merchant_name) AS merchant_name
    FROM merchants
    GROUP BY merchant_id
) m
    ON t.merchant_id = m.merchant_id
WHERE t.purchase_value > 500
ORDER BY t.purchase_value DESC;
--Q2.Find transactions where the first payment attempt was declined but a later attempt
--on the same transaction was approved.
SELECT p1.transaction_id,
       -- First attempt details
       p1.payment_id,
       p1.attempt_no,
       p1.payment_status,
       p1.attempted_at,

    -- Subsequent attempt details
       p2.payment_id,
       p2.attempt_no,
       p2.payment_status,
       p2.attempted_at

FROM payments AS p1
INNER JOIN payments AS p2 ON p1.transaction_id=p2.transaction_id 
                             and p2.attempt_no>p1.attempt_no
        

WHERE p1.attempt_no=1 and p1.payment_status='declined' and p2.payment_status='approved'
ORDER BY p1.transaction_id,
         p1.attempted_at;
--Edge Case 1: Multiple approved attempts
--A transaction has multiple approved payment attempts. 
--Avoid reporting duplicate transaction-level investigation records.
WITH qualifying_attempts AS (
SELECT p1.transaction_id,
-- First declined attempt
       p1.payment_id as first_payment_id,
	   p1.attempt_no as first_attempt_no,
	   p1.payment_status as first_payment_status,
	   p1.attempted_at as first_attempted_at,
-- Subsequent approved attempt
       p2.payment_id as approved_payment_id,
	   p2.attempt_no as approved_attempt_no,
	   p2.payment_status as approved_payment_status,
	   p2.attempted_at as approved_attempted_at
FROM payments p1
INNER JOIN payments p2 ON p1.transaction_id=p2.transaction_id
                      and p2.attempt_no>p1.attempt_no
WHERE p1.payment_status='declined' and p2.payment_status='approved'
),
ranked_approvals AS (
SELECT *,
       ROW_NUMBER() OVER (PARTITION BY transaction_id
                          ORDER BY approved_attempt_no,
						           approved_attempted_at,
								   approved_payment_id
                         ) AS rn

FROM qualifying_attempts
)
SELECT *
FROM ranked_approvals
WHERE rn=1;
--Edge Case 2: Duplicate attempt numbers
WITH duplicate_attempts AS (
SELECT transaction_id,
       attempt_no,
	   COUNT(*) AS attempt_record_count
        -- Transaction ID
        -- Attempt number
FROM payments
GROUP BY transaction_id,
         attempt_no
HAVING count(*) > 1
)

SELECT
    p.*
FROM payments p
INNER JOIN duplicate_attempts d
ON p.transaction_id=d.transaction_id
and p.attempt_no=d.attempt_no
-- Match attempt number
ORDER BY p.transaction_id,
         p.attempt_no,
		 p.attempted_at;
--Edge Case-3:Timestamp and attempt-number inconsistencies
SELECT
    p1.transaction_id,
	-- First attempt number
	p1.attempt_no as first_attempt_no,
    -- First attempt timestamp
	p1.attempted_at as first_attempted_at,
    -- Subsequent attempt number
	p2.attempt_no as subsequent_attempt_no,
    -- Subsequent attempt timestamp
	p2.attempted_at as subsequent_attempt_at
FROM payments p1
INNER JOIN payments p2
ON p1.transaction_id=p2.transaction_id
and p1.attempt_no>p2.attempted_no 
WHERE p1.attempt_no = 1 AND p2.attempted_at < p1.attempted_at
ORDER BY p1.transaction_id,
         p2.attempt_no;


--Date:08/11/2026
--Q3.For each signup source, show total transactions and total fraud transactions.
select u.source,
       count(t.transaction_id) as total_transactions,
	   sum(case when t.class=1 then 1 else 0 end) as total_fraud_transactions
from transactions t
left join users u
on t.user_id=u.user_id
group by u.source
order by total_fraud_transactions;
--Q4.List transactions with no matching refund whose merchant's refund rate exceeds 20%. 
WITH merchant_refund_rate AS (
SELECT t.merchant_id,
	   count(distinct t.transaction_id) as total_distinct_txn,
	   count(distinct r.transaction_id) as total_refunded_txn,
	   100.0*count(distinct r.transaction_id)/nullif(count(distinct t.transaction_id),0) as refund_rate

FROM transactions AS t
left join refunds r on t.transaction_id=r.transaction_id
GROUP BY
        t.merchant_id
)
SELECT
    t.transaction_id,
    m.merchant_id,
	m.merchant_name,
	mr.refund_rate
    
FROM transactions AS t
inner join merchant_refund_rate mr on t.merchant_id=mr.merchant_id
left join refunds r on t.transaction_id=r.transaction_id
left join merchants m on t.merchant_id=m.merchant_id
WHERE r.refund_id is null and mr.refund_rate > 20
ORDER BY mr.refund_rate desc;
--Q5.Show every transaction with device type and OS, flagging rows where no match in devices.
SELECT t.transaction_id,
       d.device_id,
	   d.device_type,
	   d.os,
	   CASE 
	      WHEN t.device_id IS NULL THEN 'MISSING DEVICE ID '
          WHEN d.device_id IS NULL THEN 'Orphaned Device'
          ELSE 'Matched'
       END AS device_flag

FROM transactions AS t
LEFT JOIN devices AS d
ON t.device_id=d.device_id
ORDER BY t.transaction_id desc;
--Q6.Fraud rate (fraud / total ) by product_category sorted descending.
SELECT product_category,
       count(*) as total_txn,
	   sum(case when class=1 then 1 else 0 end) as total_fraud_txn,
	   (100.0*sum(case when class=1 then 1 else 0 end))/nullif(count(*),0) as fraud_rate
    
FROM transactions
GROUP BY product_category
ORDER BY fraud_rate desc;
--Q7.Average product_category,purchase_value and fraud count by payment_method .
SELECT payment_method,
       product_category,
	   avg(purchase_value) as average_purchase_value,
	   sum(case when class=1 then 1 else 0 end) as total_fraud_transactions
    
FROM transactions
GROUP BY payment_method,
         product_category

ORDER BY payment_method,
         average_purchase_value desc;
--Q8.Bucket users into age bands (<25, 25–40, 40–60, 60+) and show fraud rate per band.
WITH age_segmented AS (
    SELECT
        t.transaction_id,
        t.class,

        CASE
            WHEN u.age IS NULL THEN 'Unknown'
            WHEN u.age < 0 THEN 'Invalid Age'
            WHEN u.age < 25 THEN 'Under 25'
            WHEN u.age < 40 THEN '25-39'
            WHEN u.age < 60 THEN '40-59'
            ELSE '60+'
        END AS age_bands

    FROM transactions AS t

    INNER JOIN users AS u
        ON t.user_id = u.user_id
),

fraud_by_age AS (
    SELECT
        age_bands,

        COUNT(transaction_id) AS total_transactions,

        SUM(
            CASE WHEN class = 1 THEN 1 ELSE 0 END
        ) AS total_fraud_transactions,

        ROUND(
            100.0 * SUM(
                CASE WHEN class = 1 THEN 1 ELSE 0 END
            ) / NULLIF(COUNT(*), 0),
            2
        ) AS fraud_rate

    FROM age_segmented

    GROUP BY age_bands
)

SELECT *
FROM fraud_by_age

ORDER BY
    CASE
        WHEN age_bands = 'Under 25' THEN 1
        WHEN age_bands = '25-39' THEN 2
        WHEN age_bands = '40-59' THEN 3
        WHEN age_bands = '60+' THEN 4
        WHEN age_bands = 'Unknown' THEN 5
        WHEN age_bands = 'Invalid Age' THEN 6
    END;
--Date:09/11/2026
--Q9.Top 10 merchants by total refund amount in the trailing 90 days.
SELECT t.merchant_id,
       m.merchant_name,
	   sum(r.refund_amount) as total_refund_amount
FROM refunds AS r
inner join transactions t on r.transaction_id=t.transaction_id
left join merchants m on t.merchant_id=m.merchant_id
Where r.refunded_at >= CURRENT_TIMESTAMP - INTERVAL '90 days' AND r.refunded_at <= CURRENT_TIMESTAMP
GROUP BY t.merchant_id,
         m.merchant_name
ORDER BY total_refund_amount desc nulls last,
         t.merchant_id asc
LIMIT 10;
--Q10.Fraud rate by country, restricted to countries with 500+ transactions.
SELECT m.country,
       COUNT(t.transaction_id) AS total_transactions,
       SUM(CASE WHEN t.class = 1 THEN 1 ELSE 0 END) AS total_fraud_transactions,
	   ROUND(100.0 * SUM(CASE WHEN t.class = 1 THEN 1 ELSE 0 END) / NULLIF(COUNT(t.transaction_id), 0), 2) AS fraud_rate
FROM transactions AS t
INNER JOIN merchants AS m
    ON t.merchant_id = m.merchant_id
GROUP BY
    m.country
HAVING
    COUNT(t.transaction_id) >= 500
ORDER BY
    fraud_rate DESC;
--Date:10/11/2026
--Q11:For each device_type , count distinct users and fraud rate.
SELECT d.device_type,
       count(distinct t.user_id) as total_distinct_users,
	   count(t.transaction_id) as total_transaction_id,
	   sum(case when t.class=1 then 1 else 0 end) as total_fraudulent_txn,
	   round((100.0*sum(case when t.class=1 then 1 else 0 end))/nullif(count(transaction_id),0),2) as fraud_rate
FROM transactions AS t
INNER JOIN devices d 
on t.device_id=d.device_id
GROUP BY d.device_type
ORDER BY fraud_rate;
--Q12.Monthly fraud-rate trend for 2026: year-month, fraud_count, total_count, fraud_rate.
SELECT date_trunc('month',purchase_time) as month_of_purchase,
       sum(case when class=1 then 1 else 0 end) as total_fraudulent_txn,
	   count(*) as total_fraud_txn,
	   round((100.0*sum(case when class=1 then 1 else 0 end))/nullif(count(*),0),2) as fraud_rate
FROM transactions AS t
WHERE purchase_time >= TIMESTAMP '2026-01-01'AND purchase_time < TIMESTAMP '2027-01-01'
GROUP BY date_trunc('month',purchase_time) 
ORDER BY month_of_purchase;
--Q.13: Find users whose total spend exceeds the platform's average spend-per-user.
SELECT user_id,
       SUM(purchase_value) AS total_spend
FROM transactions
WHERE user_id IS NOT NULL
GROUP BY user_id
HAVING SUM(purchase_value) > (SELECT AVG(total_spend)
                              FROM (SELECT user_id,
                                   SUM(purchase_value) AS total_spend
								   FROM transactions
                                   WHERE user_id IS NOT NULL
								   GROUP BY user_id) AS user_spending)
ORDER BY total_spend DESC;
--Q.14:Flag transactions where purchase_value is more than 3× that user's own historical average. 
WITH historical_spending AS (
SELECT  t1.transaction_id,
        t1.user_id,
        t1.purchase_time,
        t1.purchase_value,
        (
            SELECT AVG(t2.purchase_value)
            FROM transactions AS t2
            WHERE t2.user_id = t1.user_id AND t2.purchase_time < t1.purchase_time
        ) AS historical_avg
FROM transactions AS t1
)
SELECT transaction_id,
       user_id,
       purchase_time,
       purchase_value,
       ROUND(historical_avg, 2) AS historical_avg,
       CASE
          WHEN historical_avg IS NULL THEN 'Insufficient History'
          WHEN purchase_value > 3 * historical_avg THEN 'Flagged'
          ELSE 'Normal'
       END AS anomaly_flag
FROM historical_spending
ORDER BY user_id, 
         purchase_time;
--Q.15: List merchants whose refund rate exceeds the platform-wide average refund rate.
SELECT t.merchant_id,
       m.merchant_name,
       COUNT(DISTINCT t.transaction_id) AS total_transactions,
       COUNT(DISTINCT r.transaction_id) AS refunded_transactions,
	   ROUND(100.0 * COUNT(DISTINCT r.transaction_id)
        / NULLIF(COUNT(DISTINCT t.transaction_id), 0),2) AS refund_rate
FROM transactions AS t
LEFT JOIN refunds AS r
     ON t.transaction_id = r.transaction_id
LEFT JOIN merchants AS m
     ON t.merchant_id = m.merchant_id
GROUP BY t.merchant_id,
    m.merchant_name

HAVING
    1.0 * COUNT(DISTINCT r.transaction_id)
    / NULLIF(COUNT(DISTINCT t.transaction_id), 0)
    >
    (
        SELECT
            1.0 * COUNT(DISTINCT r2.transaction_id)
            / NULLIF(COUNT(DISTINCT t2.transaction_id), 0)

        FROM transactions AS t2

        LEFT JOIN refunds AS r2
             ON t2.transaction_id = r2.transaction_id
    )

ORDER BY refund_rate DESC;
--Date:12/11/2026
--Q16. Find users who signed up in the last 7 days whose first transaction value sits in the
--top 1% platform-wide. 
WITH platform_threshold AS 
(
SELECT
     percentile_cont(0.99) within group (order by purchase_value) as percentile_99
FROM transactions
),

ranked_transactions AS 
(
SELECT  t.transaction_id,
        t.user_id,
        t.purchase_time,
        t.purchase_value,
		row_number() over (partition by t.user_id order by t.purchase_time asc null last,t.transaction_id asc) as rank_purchase_time
FROM transactions AS t
WHERE t.user_id IS NOT NULL
),
first_transactions 
AS 
(
SELECT *
FROM ranked_transactions
WHERE rank_purchase_time=1
)

SELECT u.user_id,
       u.signup_time,
	   ft.transaction_id,
	   ft.purchase_value
FROM users AS u
INNER JOIN first_transactions AS ft
    ON u.user_id = ft.user_id
CROSS JOIN platform_threshold AS p
WHERE u.signup_time >= CURRENT_TIMESTAMP - INTERVAL '7 days'
  AND ft.purchase_time >= u.signup_time
  AND u.signup_time <= CURRENT_TIMESTAMP
  AND ft.purchase_value >= p.percentile_99
ORDER BY ft.purchase_value desc;
--Date:13/11/2026
--Q.17:Identify transactions from an ip_address also used by 3+ other distinct 
--distinct user_id.
SELECT transaction_id,
       user_id,
	   ip_address,
	   purchase_time,
	   purchase_value
FROM transactions AS t
WHERE t.ip_address IN 
(
SELECT ip_address
FROM transactions
WHERE ip_address is not null
GROUP BY ip_address
HAVING count(distinct user_id )>= 4
)
ORDER BY ip_address,purchase_time;
--Q.18: Find users flagged fraud (class = 1) whootherwise have 10+ prior clean, approved transactions — 
--candidates for false-positive review. 
WITH flagged_transactions AS (
 SELECT
        t1.user_id,
        t1.transaction_id AS flagged_transaction_id,
        t1.purchase_time AS flagged_at,
        t1.purchase_value,

        (
            SELECT COUNT(*)
            FROM transactions AS t2
            WHERE t2.user_id = t1.user_id
              AND t2.purchase_time < t1.purchase_time
              AND t2.class = 0
              AND EXISTS (
                  SELECT 1
                  FROM payments AS p
                  WHERE p.transaction_id = t2.transaction_id
                    AND p.payment_status = 'approved'
                    AND p.attempted_at < t1.purchase_time
              )
        ) AS prior_clean_approved_count

    FROM transactions AS t1

    WHERE t1.class = 1
      AND NOT EXISTS (
          SELECT 1
          FROM transactions AS t3
          WHERE t3.user_id = t1.user_id
            AND t3.purchase_time < t1.purchase_time
            AND t3.class = 1
      )
)

SELECT
    user_id,
    flagged_transaction_id,
    flagged_at,
    purchase_value,
    prior_clean_approved_count

FROM flagged_transactions

WHERE prior_clean_approved_count >= 10

ORDER BY flagged_at DESC;
--Q.19:For each user, compute the gap in minutes betweenconsecutive transactions.
WITH transaction_history AS (
    SELECT
        t.user_id,
        t.transaction_id,
        t.purchase_time,
        t.purchase_value,

        LAG(t.purchase_time) OVER (
            PARTITION BY t.user_id
            ORDER BY t.purchase_time, t.transaction_id
        ) AS previous_purchase_time

    FROM transactions AS t
    WHERE t.purchase_time IS NOT NULL
)

SELECT
    user_id,
    transaction_id,
    purchase_time,
    previous_purchase_time,

    ROUND(
        EXTRACT(
            EPOCH FROM (purchase_time - previous_purchase_time)
        ) / 60.0,
        2
    ) AS gap_minutes

FROM transaction_history

ORDER BY
    user_id,
    purchase_time,
    transaction_id;
--Q.20: Rank each user's transactions by purchase_value descending. 
SELECT
    user_id,
    transaction_id,
    purchase_value,
    purchase_time,
	rank() over (partition by user_id order by purchase_value desc) as purchase_value_rank
FROM transactions
ORDER BY
    user_id,
    purchase_value_rank,
    transaction_id;
--Q.21:7-day rolling sum of transaction count and value per user.
SELECT
    user_id,
    transaction_id,
    purchase_time,
    purchase_value,
	count(*) over (partition by user_id order by purchase_time range between interval '7 days' preceding 
	and current row) as rolling_7d_transaction_count,
	sum(purchase_value) over (partition by user_id order by purchase_time range between interval '7 days' preceding 
	and current row) as rolling_7d_purchase_amount
FROM transactions
WHERE purchase_time IS NOT NULL
ORDER BY user_id,
         purchase_time,
         transaction_id;
--Q.22: For each merchant, compute each transaction's percentile rank by value to surface outliers. 
SELECT
    merchant_id,
    transaction_id,
    purchase_time,
    purchase_value,
	percent_rank() over (partition by merchant_id order by purchase_value ) as transaction_percentile_rank
FROM transactions
WHERE purchase_value IS NOT NULL
ORDER BY
    merchant_id,
    transaction_percentile_rank DESC,
    transaction_id;
--Q.23: Find each user's first transaction and compare its value to how old the account was at that purchase.
WITH ranked_transactions AS 
(
SELECT  t.user_id,
        t.transaction_id,
        t.purchase_time,
        t.purchase_value,
		row_number() over (partition by t.user_id order by t.purchase_time,t.transaction_id) as ranked_txn
FROM transactions AS t
WHERE t.purchase_time IS NOT NULL
)
SELECT
    u.user_id,
    u.signup_time,
    rt.transaction_id AS first_transaction_id,
    rt.purchase_time AS first_purchase_time,
    rt.purchase_value AS first_purchase_value,
	round(extract(epoch from (rt.purchase_time - u.signup_time))/3600.0,2) as account_age_hours

FROM ranked_transactions AS rt
INNER JOIN users AS u
    ON rt.user_id = u.user_id
WHERE rt.ranked_txn=1
ORDER BY u.user_id;
--Q.24:Running (cumulative) fraud rate ordered by date
WITH daily_summary AS 
(
SELECT  purchase_time::date AS d,
        COUNT(*) AS daily_transactions,
        COUNT(*) FILTER (WHERE class = 1) AS daily_fraud
FROM transactions
WHERE purchase_time IS NOT NULL
GROUP BY purchase_time::date
),
cumulative_summary AS 
(
SELECT d,
       SUM(daily_transactions) OVER (ORDER BY d ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_transactions,
	   SUM(daily_fraud) OVER (ORDER BY d ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_fraud
FROM daily_summary
)
SELECT
    d AS transaction_date,
    cumulative_transactions,
    cumulative_fraud,
	ROUND(100.0 * cumulative_fraud/ NULLIF(cumulative_transactions, 0),2 ) AS cumulative_fraud_rate_pct
FROM cumulative_summary
ORDER BY transaction_date;
--Q.25:Flag users with 5+ transactions in any rolling 1-hour window.
WITH transaction_velocity AS 
(
SELECT user_id,
       transaction_id,
       purchase_time,
       purchase_value,
       COUNT(*) OVER (PARTITION BY user_id ORDER BY purchase_time RANGE BETWEEN INTERVAL '1 hour' PRECEDING
                      AND CURRENT ROW) AS txn_count_1h
FROM transactions
WHERE purchase_time IS NOT NULL  AND user_id IS NOT NULL
)
SELECT
    user_id,
    transaction_id,
    purchase_time,
    purchase_value,
    txn_count_1h,
    'High Velocity' AS velocity_flag
FROM transaction_velocity
WHERE txn_count_1h >= 5
ORDER BY user_id,
         purchase_time,
         transaction_id;
--Q.26: Flag "high-value order from a new account": purchase_value > 300 within 24 hours of signup_time . 
-- Return user_id ,transaction_id , hours since signup.
SELECT
    t.user_id,
    t.transaction_id,
	ROUND(EXTRACT(EPOCH from (t.purchase_time - u.signup_time))/3600.0,2) as hours_since_signup
FROM transactions AS t
INNER JOIN users AS u ON t.user_id = u.user_id
WHERE t.purchase_value > 300 AND t.purchase_time >= u.signup_time
AND t.purchase_time <= u.signup_time + INTERVAL '24 hours'
ORDER BY t.user_id,
         t.purchase_time;
--Q.27: Flag transactions where shipping_address <> billing_address and the value is in that user's top decile.
WITH ranked_transactions AS 
(
SELECT  user_id,
        transaction_id,
        purchase_time,
        purchase_value,
        shipping_address,
        billing_address,
		PERCENT_RANK() OVER (PARTITION BY user_id ORDER BY purchase_value asc) as value_percentile_rank
FROM transactions
WHERE purchase_value IS NOT NULL
)

SELECT
    user_id,
    transaction_id,
    purchase_value,
    value_percentile_rank,
    'Address Mismatch + High Value' AS risk_flag

FROM ranked_transactions
WHERE shipping_address <> billing_address  AND value_percentile_rank>=0.90
ORDER BY user_id,
         value_percentile_rank DESC,
         transaction_id;
--Q.28: For each user, count failed payments followed by an approval 
-- within 10 minutes — a card-testing pattern.
WITH payment_history AS 
(
SELECT  t.user_id,
        p.payment_id,
        p.transaction_id,
        p.payment_status,
        p.attempted_at
FROM payments AS p
INNER JOIN transactions t ON p.transaction_id = t.transaction_id
WHERE p.attempted_at IS NOT NULL
)
SELECT
    p1.user_id,
	count(*) as failed_payment_attempts
FROM payment_history AS p1
WHERE p1.payment_status = 'failed'
AND EXISTS (
      SELECT 1
      FROM payment_history AS p2
	  WHERE p2.user_id = p1.user_id
      AND p2.payment_status = 'approved'
      AND p2.attempted_at > p1.attempted_at
      AND p2.attempted_at <=
          p1.attempted_at + INTERVAL '10 minutes'
)
GROUP BY p1.user_id
ORDER BY failed_payment_attempts DESC;
--Q.29: Using CASE WHEN , bucket transactions per payment_method into declined-only,
-- declined-then-approved, approved-first-try
WITH payment_summary AS (
    SELECT
        t.transaction_id,
        t.payment_method,

        COUNT(*) FILTER (
            WHERE p.payment_status = 'declined'
        ) AS declined_count,

        COUNT(*) FILTER (
            WHERE p.payment_status = 'approved'
        ) AS approved_count,

        MIN(p.attempt_no) FILTER (
            WHERE p.payment_status = 'declined'
        ) AS first_declined_attempt,

        MIN(p.attempt_no) FILTER (
            WHERE p.payment_status = 'approved'
        ) AS first_approved_attempt,

        MIN(p.attempt_no) AS first_attempt

    FROM transactions AS t
    INNER JOIN payments AS p
        ON t.transaction_id = p.transaction_id

    GROUP BY
        t.transaction_id,
        t.payment_method
),

classified_transactions AS (
    SELECT
        transaction_id,
        payment_method,

        CASE
            WHEN declined_count > 0
                 AND approved_count = 0
            THEN 'declined-only'

            WHEN first_approved_attempt = first_attempt
            THEN 'approved-first-try'

            WHEN first_declined_attempt < first_approved_attempt
            THEN 'declined-then-approved'

            ELSE 'other'
        END AS payment_outcome

    FROM payment_summary
)

SELECT
    payment_method,

    COUNT(*) FILTER (
        WHERE payment_outcome = 'declined-only'
    ) AS declined_only,

    COUNT(*) FILTER (
        WHERE payment_outcome = 'declined-then-approved'
    ) AS declined_then_approved,

    COUNT(*) FILTER (
        WHERE payment_outcome = 'approved-first-try'
    ) AS approved_first_try

FROM classified_transactions

GROUP BY payment_method

ORDER BY payment_method;
--Q.30: Dollar-weighted fraud rate per category:SUM(purchase_value) FILTER (WHERE class = 1) / SUM(purchase_value).
SELECT
    product_category,
	sum(purchase_value) as total_purchase_value,
	sum(purchase_value) filter (where class=1) as total_fraudulent_purchase_value,
	round((100.0*sum(purchase_value) filter (where class=1))/nullif(sum(purchase_value),0),2) as dollar_weighted_fraud_rate
FROM transactions
WHERE purchase_value IS NOT NULL
GROUP BY product_category
ORDER BY dollar_weighted_fraud_rate DESC;
--Date:17/11/2026
--Q.31: Flag orders placed 1am–4am local time from a device_id first seen in the last 24 hours
WITH device_history AS 
(
 SELECT
        device_id,
		min(purchase_time)as first_seen
FROM transactions
WHERE device_id IS NOT NULL
AND purchase_time IS NOT NULL
GROUP BY device_id
)

SELECT
    t.transaction_id,
    t.user_id,
    t.device_id,
    t.purchase_time,
    d.first_seen,
	ROUND(EXTRACT(EPOCH from (t.purchase_time-d.first_seen))/3600.0,2) as hour_since_first_seen
FROM transactions AS t
INNER JOIN device_history AS d
    ON t.device_id = d.device_id

WHERE 
    t.purchase_time IS NOT NULL
      -- Orders between 01:00 and 04:00 (exclusive)
    AND EXTRACT(HOUR FROM t.purchase_time) >= 1
    AND EXTRACT(HOUR FROM t.purchase_time) < 4

    -- Device first observed within the preceding 24 hours
    AND t.purchase_time >= d.first_seen
    AND t.purchase_time <=
        d.first_seen + INTERVAL '24 hours'

ORDER BY
    t.purchase_time,
    t.transaction_id;
--Topics:Velocity checks (Q.32-Q.35)
--32. Users with more than 3 transactions in a single calendar day.
SELECT
    user_id,
	date_trunc('day',purchase_time) transaction_date,
	count(*) as daily_txn

FROM transactions
WHERE purchase_time IS NOT NULL
GROUP BY user_id,
         transaction_date
HAVING count(*)>3

ORDER BY daily_txn DESC,
         user_id,
         transaction_date;
--Q.33:[Amazon scenario · Velocity Checks] Same card_last4 used across 4+ distinct user_id within 1 hour.
WITH card_velocity AS 
(
SELECT  t1.transaction_id,
        t1.user_id,
        t1.card_last4,
        t1.purchase_time,
		(
          SELECT count (distinct user_id)
          FROM transactions AS t2
		  WHERE t2.card_last4 = t1.card_last4 and
		  AND t2.purchase_time >=t1.purchase_time - INTERVAL '1 hour'
		  AND AND t2.purchase_time <= t1.purchase_time
) AS distinct_users_1h
FROM transactions AS t1
WHERE t1.card_last4 IS NOT NULL 
      AND t1.purchase_time IS NOT NULL 
	  AND t1.user_id IS NOT NULL
)

SELECT
    transaction_id,
    user_id,
    card_last4,
    purchase_time,
    distinct_users_1h

FROM card_velocity
WHERE user_id>4
ORDER BY
    distinct_users_1h DESC,
    purchase_time,
    transaction_id;
--Q34: Devices Above the 95th Percentile of Average Daily Transactions
WITH daily_device_transactions AS 
(
SELECT device_id,
       purchase_time::date AS transaction_date,
       COUNT(*) AS daily_transaction_count
FROM transactions
WHERE device_id IS NOT NULL AND purchase_time IS NOT NULL
GROUP BY device_id,
         purchase_time::date
),
device_average AS 
(
SELECT device_id,
       AVG(daily_transaction_count) AS avg_daily_transactions
FROM daily_device_transactions
GROUP BY device_id
),
percentile_threshold AS 
(
SELECT PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY avg_daily_transactions) AS p95_threshold
FROM device_average
)
SELECT
    d.device_id,
    ROUND(d.avg_daily_transactions, 2) AS avg_daily_transactions,
    ROUND(p.p95_threshold::numeric, 2) AS p95_threshold,
    'High Device Velocity' AS risk_flag
FROM device_average AS d
CROSS JOIN percentile_threshold AS p
WHERE d.avg_daily_transactions > p.p95_threshold
ORDER BY
    d.avg_daily_transactions DESC,
    d.device_id;
--35.[Topic: Velocity Checks] Per ip_address , count distinct users and transactions in
--rolling 15-minute windows; flag >10 transactions/15min.
SELECT
    t1.ip_address,
    t1.transaction_id,
    t1.purchase_time,
	count(distinct t1.user_id) distinct_users_15m,
	count(*) as transaction_count_15m,
    'High IP Transaction Velocity' as risk_flag

FROM transactions AS t1 
INNER JOIN transactions AS t2 ON t1.ip_address=t2.ip_address
AND t2.purchase_time BETWEEN t1.purchase_time - INTERVAL '15 minutes' AND t1.purchase_time
WHERE t1.ip_address IS NOT NULL
      AND t1.purchase_time IS NOT NULL
GROUP BY
    t1.ip_address,
    t1.transaction_id,
    t1.purchase_time

HAVING COUNT(t2.transaction_id) > 10

ORDER BY  transaction_count_15m DESC,
          t1.purchase_time,
          t1.transaction_id;
--Date:29/11/2026
--Topics: Debugging the SQL queries
'''Q.36:[Debug] This fraud-rate-by-category query returns NULL for every row — find the bug.
SELECT product_category, 
       AVG(class) AS fraud_rate
FROM transactions
WHERE class = 'true'
GROUP BY product_category;'''
SELECT product_category,
       count(*) as total_transactions,
	   count(*) filter (WHERE class=1) as fradulent_transactions,
	   ROUND((100.0*count(*) filter (WHERE class=1))/nullif(count(*),0),2) as fraud_rate
FROM transactions
WHERE class IN (0,1)
GROUP BY product_category
ORDER BY fraud_rate DESC;
'''Q37. [Debug] This fails with "window function not allowed in WHERE clause" — fix it.
SELECT user_id, purchase_time
FROM transactions
WHERE LAG(purchase_time) OVER (PARTITION BY user_id ORDER BY purchase_time) 
IS NOT NULL;'''
WITH transaction_history AS (
    SELECT
        user_id,
        purchase_time,
		LAG(purchase_time) OVER (PARTITION BY user_id ORDER BY purchase_time) as previous_purchase_time
FROM transactions
)
SELECT
    user_id,
    purchase_time
FROM transaction_history 
WHERE previous_purchase_time is not null;
'''Q38. [Debug] This refund-ratio query double-counts refunds because of a fan-out join.
SELECT m.merchant_id, SUM(r.refund_amount) / SUM(t.purchase_value) AS 
refund_ratio
FROM merchants m
JOIN transactions t ON t.merchant_id = m.merchant_id
JOIN payments p ON p.transaction_id = t.transaction_id
JOIN refunds r ON r.transaction_id = t.transaction_id
GROUP BY m.merchant_id;'''
-- Q38: Debugging Refund Ratio Calculation
-- Domain: Merchant Risk Analytics
-- Topic: Fan-Out Joins and Pre-Aggregation
WITH refund_summary AS 
(
SELECT transaction_id,
       SUM(refund_amount) AS total_refund_amount
FROM refunds
GROUP BY transaction_id
)
SELECT m.merchant_id,
       SUM(t.purchase_value) AS total_purchase_value,
	   COALESCE(SUM(r.total_refund_amount), 0) AS total_refund_amount,
	   ROUND(COALESCE(SUM(r.total_refund_amount), 0)::numeric/ NULLIF(SUM(t.purchase_value), 0),4) AS refund_ratio
FROM merchants AS m
INNER JOIN transactions AS t ON t.merchant_id = m.merchant_id
LEFT JOIN refund_summary AS r ON t.transaction_id = r.transaction_id
GROUP BY m.merchant_id
ORDER BY refund_ratio DESC NULLS LAST,
         m.merchant_id;
--Date:30/11/2026
'''Q.39:[Debug] This correlated subquery is correct but times out at 10M+ rows — rewrite it to scale.
SELECT t.transaction_id, t.user_id, t.purchase_value
FROM transactions t
WHERE t.purchase_value > (
SELECT AVG(t2.purchase_value) FROM transactions t2 WHERE t2.user_id = 
t.user_id
);'''
WITH user_average AS 
(
 SELECT
        user_id,
		avg(purchase_value) as average_purchase_value
FROM transactions
WHERE user_id IS NOT NULL
GROUP BY user_id
)
SELECT
    t.transaction_id,
    t.user_id,
    t.purchase_value

FROM transactions AS t
INNER JOIN user_average u
ON t.user_id=u.user_id
WHERE WHERE t.purchase_value > u.average_purchase_value;
'''Q.40:[Debug] Grouping by AVG(purchase_value) OVERDATE(purchase_time) silently misbuckets timezone-shifted
midnight transactions — fix it.
SELECT DATE(purchase_time) AS day, COUNT(*) 
FROM transactions 
GROUP BY DATE(purchase_time);'''
WITH localized_transactions AS 
(
SELECT  transaction_id,
        purchase_time,
		purchase_time AT TIME ZONE 'Asia/Kolkata' AS local_purchase_time
FROM transactions
WHERE purchase_time IS NOT NULL
)
SELECT local_purchase_time::date AS transaction_date,
       COUNT(*) AS daily_transaction_count

FROM localized_transactions
GROUP BY local_purchase_time::date
ORDER BY transaction_date;
--Date:01/12/2026
--Q49. [Topic: Risk Scoring] Compute a merchant risk score from refund ratio, decline rate,
--and fraud-flagged share — each z-scored and combined with weights you choose.
-- Q49: Composite Merchant Risk Scoring
-- Domain: Merchant Risk Analytics
-- Topic: Z-Score Standardization and Weighted Risk Scoring
WITH refund_summary AS 
(
SELECT transaction_id,
       SUM(refund_amount) AS total_refund_amount
FROM refunds
GROUP BY transaction_id
),
payment_summary AS 
(
SELECT transaction_id,
       COUNT(*) AS total_payment_attempts,
       COUNT(*) FILTER(WHERE payment_status = 'declined') AS declined_attempts
FROM payments
GROUP BY transaction_id
),
merchant_metrics AS 
(
SELECT t.merchant_id,
       COUNT(*) AS total_transactions,
	   -- Value-based refund ratio
       COALESCE(SUM(r.total_refund_amount), 0)::numeric
        / NULLIF(SUM(t.purchase_value), 0) AS refund_ratio,
	   -- Attempt-based payment decline rate
        COALESCE(SUM(p.declined_attempts), 0)::numeric
        / NULLIF(SUM(p.total_payment_attempts), 0)AS decline_rate,
       -- Fraud-flagged share
        COUNT(*) FILTER (WHERE t.class = 1)::numeric
        / NULLIF(
            COUNT(*) FILTER (WHERE t.class IN (0, 1)), 0) AS fraud_share
FROM transactions AS t
LEFT JOIN refund_summary AS r
        ON t.transaction_id = r.transaction_id
LEFT JOIN payment_summary AS p
        ON t.transaction_id = p.transaction_id
WHERE t.merchant_id IS NOT NULL
GROUP BY t.merchant_id
),

eligible_merchants AS 
(
SELECT *
FROM merchant_metrics
WHERE refund_ratio IS NOT NULL
      AND decline_rate IS NOT NULL
      AND fraud_share IS NOT NULL
),

population_statistics AS
(
SELECT AVG(refund_ratio) AS mean_refund_ratio,
       STDDEV_POP(refund_ratio) AS std_refund_ratio,
	   AVG(decline_rate) AS mean_decline_rate,
       STDDEV_POP(decline_rate) AS std_decline_rate,
       AVG(fraud_share) AS mean_fraud_share,
       STDDEV_POP(fraud_share) AS std_fraud_share
FROM eligible_merchants
),
standardized_metrics AS 
(
SELECT m.merchant_id,
       m.total_transactions,
       m.refund_ratio,
       m.decline_rate,
       m.fraud_share,
COALESCE((m.refund_ratio - s.mean_refund_ratio)/ NULLIF(s.std_refund_ratio, 0),0) AS refund_zscore,
COALESCE((m.decline_rate - s.mean_decline_rate)/ NULLIF(s.std_decline_rate, 0),0) AS decline_zscore,
COALESCE( (m.fraud_share - s.mean_fraud_share) / NULLIF(s.std_fraud_share, 0),0) AS fraud_zscore
FROM eligible_merchants AS m
CROSS JOIN population_statistics AS s
),
merchant_scores AS 
(
SELECT *,
       0.30 * refund_zscore + 0.25 * decline_zscore + 0.45 * fraud_zscore AS risk_score
FROM standardized_metrics
)

SELECT merchant_id,
       total_transactions,
	   ROUND(refund_ratio * 100, 2) AS refund_ratio_pct,
       ROUND(decline_rate * 100, 2) AS decline_rate_pct,
       ROUND(fraud_share * 100, 2) AS fraud_share_pct,

      ROUND(refund_zscore, 4) AS refund_zscore,
      ROUND(decline_zscore, 4) AS decline_zscore,
      ROUND(fraud_zscore, 4) AS fraud_zscore,
      ROUND(risk_score, 4) AS merchant_risk_score,
      DENSE_RANK() OVER (    ORDER BY risk_score DESC) AS risk_rank
FROM merchant_scores
ORDER BY risk_rank,
         merchant_id;
--Date:02/12/2026
--Q55. Find device_id /ip_address pairs that appear on both a fraud and a non-fraud
--transaction — ambiguous signals that should lower confidence in a single-feature rule.
SELECT
    device_id,
    ip_address,
	count(*) as total_transactions,
	sum(case when class=1 then 1 else 0 end)as total_fraud_transactions,
	sum(case when class=0 then 1 else 0 end) as total_legitimate_transactions,
	ROUND((100.0*sum(case when class=1 then 1 else 0 end))/nullif(count(*),0),2) as fraud_rate_pct
FROM transactions
WHERE device_id IS NOT NULL
     AND ip_address IS NOT NULL
     AND class IN (0, 1)
GROUP BY device_id,
         ip_address
HAVING sum(case when class=1 then 1 else 0 end)>=1
       AND sum(case when class=0 then 1 else 0 end)>=1
ORDER BY fraud_rate_pct DESC,
         device_id,
         ip_address;
--Date:07/12/2026
--Q61. [Topic: Risk Segmentation] Segment users into Low/Medium/High tiers by
-- composite-score thresholds; report user count and average order value per tier.
WITH user_risk_segments AS 
(
SELECT user_id,
       composite_score,
	   CASE
           WHEN composite_score >=0 AND composite_score<30 THEN 'LOW'
		   WHEN composite_Score >=30 AND composite_score <70 THEN 'MEDIUM'
		   WHEN composite_Score >=70 AND Composite_Score <=100 THEN 'HIGH'
		   ELSE 'Unknown'
       END AS risk_tier
FROM user_risk_scores
WHERE user_id IS NOT NULL
)
SELECT
    s.risk_tier,
	COUNT(DISTINCT s.user_id),
	ROUND(AVG(t.purchase_value)::numeric, 2) AS average_order_value
FROM user_risk_segments AS s
LEFT JOIN transaction t ON s.user_id=t.user_id
WHERE s.risk_tier <> 'UNKNOWN'
GROUP BY s.risk_tier
ORDER BY 
       CASE risk_tier
		WHEN 'Low' THEN 1
		WHEN 'Medium' THEN 2
		WHEN 'High' THEN 3
	   END;
--Date:08/12/2026
'''Q78.[Debug] This risk-score query throws a divide-by-zero for merchants with 0
transactions in the lookback window.
SELECT merchant_id, SUM(refund_amount) / SUM(purchase_value) AS refund_ratio
FROM merchant_window
GROUP BY merchant_id;
'''
WITH merchant_summary AS
(
SELECT merchant_id,
       SUM(refund_amount) AS total_refund_amount,
       SUM(purchase_value) AS total_purchase_value
FROM merchant_window
GROUP BY merchant_id
)
SELECT merchant_id,
       total_refund_amount,
       total_purchase_value,
       ROUND(total_refund_amount::numeric/ NULLIF(total_purchase_value, 0),4) AS refund_ratio,
       CASE
        WHEN total_purchase_value IS NULL
          OR total_purchase_value <= 0
          OR total_refund_amount IS NULL
        THEN 'Unknown Risk'
         ELSE 'Eligible for Scoring'
       END AS risk_data_status
FROM merchant_summary
ORDER BY refund_ratio DESC NULLS LAST,
         merchant_id;
--Date:09/12/2026
'''Q80.[Debug] This refund-ratio query flags a merchant at 150% refund rate because of
duplicate refund rows from a retried webhook.
SELECT merchant_id, SUM(refund_amount) / SUM(purchase_value) AS refund_ratio
FROM transactions t
JOIN refunds r ON r.transaction_id = t.transaction_id
GROUP BY merchant_id;
'''
WITH deduplicated_refunds AS 
(
SELECT DISTINCT refund_id,
       transaction_id,
       refund_amount
FROM refunds
WHERE refund_id IS NOT NULL
),
refund_summary AS 
(
SELECT transaction_id,
       SUM(refund_amount) AS total_refund_amount
FROM deduplicated_refunds
GROUP BY transaction_id
)
SELECT t.merchant_id,
       COUNT(*) AS total_transactions,
       SUM(t.purchase_value) AS total_purchase_value,
       COALESCE( SUM(r.total_refund_amount), 0) AS total_refund_amount,
       ROUND(COALESCE(SUM(r.total_refund_amount), 0)::numeric
        / NULLIF(SUM(t.purchase_value), 0),4) AS refund_ratio,
       ROUND(100.0 * COALESCE(SUM(r.total_refund_amount), 0)::numeric
        / NULLIF(SUM(t.purchase_value), 0),2) AS refund_rate_pct
FROM transactions AS t
LEFT JOIN refund_summary AS r ON t.transaction_id = r.transaction_id
WHERE t.merchant_id IS NOT NULL
GROUP BY t.merchant_id
ORDER BY refund_ratio DESC NULLS LAST,
         t.merchant_id;
--Date:10/12/2026
'''79.[Debug] This velocity query returns wrong counts when purchase_time has
duplicate timestamps.
SELECT user_id, purchase_time,
COUNT(*) OVER (PARTITION BY user_id ORDER BY purchase_time
RANGE BETWEEN INTERVAL '1 hour' PRECEDING AND CURRENT ROW) 
AS cnt_1h
FROM transactions;
'''
SELECT t1.user_id,
       t1.transaction_id,
       t1.purchase_time,
	   COUNT(t2.transaction_id) AS cnt_1h
FROM transactions AS t1
INNER JOIN transactions AS t2 ON t1.user_id = t2.user_id
AND t2.purchase_time >= t1.purchase_time - INTERVAL '1 hour'
AND (t2.purchase_time < t1.purchase_time OR (t2.purchase_time = t1.purchase_time
            AND t2.transaction_id <= t1.transaction_id ))
WHERE t1.purchase_time IS NOT NULL
       AND t1.user_id IS NOT NULL

GROUP BY t1.user_id,
         t1.transaction_id,
         t1.purchase_time
ORDER BY t1.user_id,
         t1.purchase_time,
         t1.transaction_id;
