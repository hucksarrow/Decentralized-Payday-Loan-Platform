(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_LOAN_EXISTS (err u101))
(define-constant ERR_NO_LOAN (err u102))
(define-constant ERR_INSUFFICIENT_FUNDS (err u103))
(define-constant ERR_LOAN_NOT_DUE (err u104))
(define-constant ERR_INVALID_AMOUNT (err u105))
(define-constant ERR_INVALID_INCOME (err u106))
(define-constant ERR_LOAN_OVERDUE (err u107))
(define-constant ERR_ALREADY_REPAID (err u108))
(define-constant CREDIT_SCORE_EXCELLENT u800)
(define-constant CREDIT_SCORE_GOOD u600)
(define-constant CREDIT_SCORE_FAIR u400)
(define-constant CREDIT_SCORE_POOR u200)
(define-constant CREDIT_SCORE_DEFAULT u500)

(define-constant ERR_RENEWAL_NOT_ALLOWED (err u200))
(define-constant ERR_TOO_EARLY_TO_RENEW (err u201))
(define-constant ERR_MAX_RENEWALS_REACHED (err u202))
(define-constant ERR_RENEWAL_FEE_INSUFFICIENT (err u203))

(define-constant ERR_NOT_INSURED (err u300))
(define-constant ERR_CLAIM_ALREADY_FILED (err u301))
(define-constant ERR_INSURANCE_POOL_DEPLETED (err u302))
(define-constant ERR_CLAIM_NOT_VERIFIED (err u303))

(define-constant ERR_NOT_EARLY (err u400))
(define-constant ERR_EARLY_REPAYMENT_CLAIMED (err u401))

(define-data-var early-repayment-discount-rate uint u2000)
(define-data-var early-repayment-threshold-blocks uint u1008)

(define-data-var insurance-pool-balance uint u0)
(define-data-var insurance-premium-rate uint u200)
(define-data-var max-claim-percentage uint u5000)

(define-data-var max-renewals-per-loan uint u2)
(define-data-var renewal-fee-base uint u1000000)
(define-data-var renewal-window-blocks uint u144)


(define-data-var total-loans-issued uint u0)
(define-data-var total-amount-loaned uint u0)
(define-data-var platform-fee-rate uint u500)
(define-data-var max-loan-to-income-ratio uint u3000)
(define-data-var loan-duration-blocks uint u2016)

(define-data-var referral-reward-pool uint u0)
(define-data-var referrer-reward-amount uint u1000000)
(define-data-var referee-reward-amount uint u500000)

(define-map loans
  { borrower: principal }
  {
    amount: uint,
    due-date: uint,
    interest-rate: uint,
    repaid: bool,
    income-verified: uint,
    created-at: uint,
  }
)

(define-map user-income
  { user: principal }
  {
    monthly-income: uint,
    last-updated: uint,
    verification-count: uint,
  }
)

(define-map income-verifiers
  { verifier: principal }
  { authorized: bool }
)

(define-map loan-pool
  { provider: principal }
  { amount: uint }
)

;; Helper function to get minimum of two values
(define-read-only (min-uint
    (a uint)
    (b uint)
  )
  (if (<= a b)
    a
    b
  )
)

(define-public (add-income-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-set income-verifiers { verifier: verifier } { authorized: true }))
  )
)

(define-public (remove-income-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-delete income-verifiers { verifier: verifier }))
  )
)

(define-public (verify-income
    (user principal)
    (monthly-income uint)
  )
  (let (
      (verifier-data (map-get? income-verifiers { verifier: tx-sender }))
      (current-data (default-to {
        monthly-income: u0,
        last-updated: u0,
        verification-count: u0,
      }
        (map-get? user-income { user: user })
      ))
    )
    (asserts! (is-some verifier-data) ERR_UNAUTHORIZED)
    (asserts! (get authorized (unwrap-panic verifier-data)) ERR_UNAUTHORIZED)
    (asserts! (> monthly-income u0) ERR_INVALID_INCOME)
    (ok (map-set user-income { user: user } {
      monthly-income: monthly-income,
      last-updated: stacks-block-height,
      verification-count: (+ (get verification-count current-data) u1),
    }))
  )
)

(define-public (provide-liquidity)
  (let (
      (amount (stx-get-balance tx-sender))
      (current-pool (default-to u0 (get amount (map-get? loan-pool { provider: tx-sender }))))
    )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (ok (map-set loan-pool { provider: tx-sender } { amount: (+ current-pool amount) }))
  )
)

(define-public (withdraw-liquidity (amount uint))
  (let (
      (current-pool (default-to u0 (get amount (map-get? loan-pool { provider: tx-sender }))))
      (contract-balance (stx-get-balance (as-contract tx-sender)))
    )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= amount current-pool) ERR_INSUFFICIENT_FUNDS)
    (asserts! (<= amount contract-balance) ERR_INSUFFICIENT_FUNDS)
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    (ok (map-set loan-pool { provider: tx-sender } { amount: (- current-pool amount) }))
  )
)

(define-public (request-loan (amount uint))
  (let (
      (existing-loan (map-get? loans { borrower: tx-sender }))
      (income-data (map-get? user-income { user: tx-sender }))
      (monthly-income (get monthly-income (unwrap! income-data ERR_INVALID_INCOME)))
      (max-loan-amount (/ (* monthly-income (var-get max-loan-to-income-ratio)) u10000))
      (interest-rate (calculate-interest-rate monthly-income amount))
      (contract-balance (stx-get-balance (as-contract tx-sender)))
    )
    (asserts! (is-none existing-loan) ERR_LOAN_EXISTS)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= amount max-loan-amount) ERR_INVALID_AMOUNT)
    (asserts! (>= contract-balance amount) ERR_INSUFFICIENT_FUNDS)
    (asserts! (> monthly-income u0) ERR_INVALID_INCOME)
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    (map-set loans { borrower: tx-sender } {
      amount: amount,
      due-date: (+ stacks-block-height (var-get loan-duration-blocks)),
      interest-rate: interest-rate,
      repaid: false,
      income-verified: monthly-income,
      created-at: stacks-block-height,
    })
    (var-set total-loans-issued (+ (var-get total-loans-issued) u1))
    (var-set total-amount-loaned (+ (var-get total-amount-loaned) amount))
    (ok amount)
  )
)

(define-public (repay-loan)
  (let (
      (loan-data (unwrap! (map-get? loans { borrower: tx-sender }) ERR_NO_LOAN))
      (principal-amount (get amount loan-data))
      (interest-amount (/ (* principal-amount (get interest-rate loan-data)) u10000))
      (total-repayment (+ principal-amount interest-amount))
      (platform-fee (/ (* interest-amount (var-get platform-fee-rate)) u10000))
      (borrower-balance (stx-get-balance tx-sender))
    )
    (asserts! (not (get repaid loan-data)) ERR_ALREADY_REPAID)
    (asserts! (>= borrower-balance total-repayment) ERR_INSUFFICIENT_FUNDS)
    (try! (stx-transfer? (- total-repayment platform-fee) tx-sender
      (as-contract tx-sender)
    ))
    (try! (stx-transfer? platform-fee tx-sender CONTRACT_OWNER))
    (map-set loans { borrower: tx-sender } (merge loan-data { repaid: true }))
    (ok total-repayment)
  )
)

(define-public (liquidate-loan (borrower principal))
  (let (
      (loan-data (unwrap! (map-get? loans { borrower: borrower }) ERR_NO_LOAN))
      (due-date (get due-date loan-data))
    )
    (asserts! (not (get repaid loan-data)) ERR_ALREADY_REPAID)
    (asserts! (> stacks-block-height due-date) ERR_LOAN_NOT_DUE)
    (map-set loans { borrower: borrower } (merge loan-data { repaid: true }))
    (ok true)
  )
)

(define-public (update-platform-settings
    (fee-rate uint)
    (max-ratio uint)
    (duration uint)
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set platform-fee-rate fee-rate)
    (var-set max-loan-to-income-ratio max-ratio)
    (var-set loan-duration-blocks duration)
    (ok true)
  )
)

(define-read-only (get-loan-details (borrower principal))
  (map-get? loans { borrower: borrower })
)

(define-read-only (get-user-income (user principal))
  (map-get? user-income { user: user })
)

(define-read-only (get-platform-stats)
  {
    total-loans: (var-get total-loans-issued),
    total-amount: (var-get total-amount-loaned),
    contract-balance: (stx-get-balance (as-contract tx-sender)),
    fee-rate: (var-get platform-fee-rate),
    max-ratio: (var-get max-loan-to-income-ratio),
    loan-duration: (var-get loan-duration-blocks),
  }
)

(define-read-only (calculate-interest-rate
    (monthly-income uint)
    (loan-amount uint)
  )
  (let (
      (base-rate u1000)
      (risk-multiplier (/ (* loan-amount u1000) monthly-income))
    )
    (+ base-rate (min-uint risk-multiplier u2000))
  )
)

(define-read-only (get-max-loan-amount (user principal))
  (match (map-get? user-income { user: user })
    income-data (/ (* (get monthly-income income-data) (var-get max-loan-to-income-ratio))
      u10000
    )
    u0
  )
)

(define-read-only (is-loan-overdue (borrower principal))
  (match (map-get? loans { borrower: borrower })
    loan-data (and
      (not (get repaid loan-data))
      (> stacks-block-height (get due-date loan-data))
    )
    false
  )
)

(define-read-only (calculate-repayment-amount (borrower principal))
  (match (map-get? loans { borrower: borrower })
    loan-data (let (
        (principal-amount (get amount loan-data))
        (interest-amount (/ (* principal-amount (get interest-rate loan-data)) u10000))
      )
      (some (+ principal-amount interest-amount))
    )
    none
  )
)

(define-read-only (get-liquidity-provider-balance (provider principal))
  (default-to u0 (get amount (map-get? loan-pool { provider: provider })))
)

(define-map user-credit-score
  { user: principal }
  {
    score: uint,
    total-loans: uint,
    successful-repayments: uint,
    late-payments: uint,
    defaults: uint,
    last-updated: uint,
  }
)

(define-public (initialize-credit-score (user principal))
  (let ((existing-score (map-get? user-credit-score { user: user })))
    (asserts! (is-none existing-score) (err u109))
    (ok (map-set user-credit-score { user: user } {
      score: CREDIT_SCORE_DEFAULT,
      total-loans: u0,
      successful-repayments: u0,
      late-payments: u0,
      defaults: u0,
      last-updated: stacks-block-height,
    }))
  )
)

(define-public (update-credit-score-on-repayment
    (borrower principal)
    (was-late bool)
  )
  (let (
      (current-score (default-to {
        score: CREDIT_SCORE_DEFAULT,
        total-loans: u0,
        successful-repayments: u0,
        late-payments: u0,
        defaults: u0,
        last-updated: u0,
      }
        (map-get? user-credit-score { user: borrower })
      ))
      (new-score (calculate-new-credit-score current-score true was-late false))
    )
    (ok (map-set user-credit-score { user: borrower } {
      score: new-score,
      total-loans: (+ (get total-loans current-score) u1),
      successful-repayments: (+ (get successful-repayments current-score) u1),
      late-payments: (+ (get late-payments current-score)
        (if was-late
          u1
          u0
        )),
      defaults: (get defaults current-score),
      last-updated: stacks-block-height,
    }))
  )
)

(define-public (update-credit-score-on-default (borrower principal))
  (let (
      (current-score (default-to {
        score: CREDIT_SCORE_DEFAULT,
        total-loans: u0,
        successful-repayments: u0,
        late-payments: u0,
        defaults: u0,
        last-updated: u0,
      }
        (map-get? user-credit-score { user: borrower })
      ))
      (new-score (calculate-new-credit-score current-score false false true))
    )
    (ok (map-set user-credit-score { user: borrower } {
      score: new-score,
      total-loans: (+ (get total-loans current-score) u1),
      successful-repayments: (get successful-repayments current-score),
      late-payments: (get late-payments current-score),
      defaults: (+ (get defaults current-score) u1),
      last-updated: stacks-block-height,
    }))
  )
)

(define-read-only (calculate-new-credit-score
    (current-data {
      score: uint,
      total-loans: uint,
      successful-repayments: uint,
      late-payments: uint,
      defaults: uint,
      last-updated: uint,
    })
    (repaid bool)
    (was-late bool)
    (defaulted bool)
  )
  (let (
      (base-score (get score current-data))
      (repayment-bonus (if repaid
        u20
        u0
      ))
      (late-penalty (if was-late
        u10
        u0
      ))
      (default-penalty (if defaulted
        u100
        u0
      ))
      (calculated-score (+ (- base-score late-penalty default-penalty) repayment-bonus))
    )
    (if (> calculated-score u1000)
      u1000
      calculated-score
    )
  )
)

(define-read-only (get-credit-score-multiplier (user principal))
  (let (
      (score-data (map-get? user-credit-score { user: user }))
      (score (get score (unwrap! score-data (ok u10000))))
    )
    (ok (if (>= score CREDIT_SCORE_EXCELLENT)
      u8000
      (if (>= score CREDIT_SCORE_GOOD)
        u9000
        (if (>= score CREDIT_SCORE_FAIR)
          u10000
          (if (>= score CREDIT_SCORE_POOR)
            u11000
            u12000
          )
        )
      )
    ))
  )
)

(define-read-only (get-user-credit-score (user principal))
  (map-get? user-credit-score { user: user })
)

(define-read-only (calculate-credit-adjusted-interest
    (monthly-income uint)
    (loan-amount uint)
    (user principal)
  )
  (let (
      (base-rate (calculate-interest-rate monthly-income loan-amount))
      (credit-multiplier (unwrap! (get-credit-score-multiplier user) base-rate))
    )
    (/ (* base-rate credit-multiplier) u10000)
  )
)

(define-map referral-codes
  { code: (string-ascii 8) }
  { referrer: principal }
)

(define-map user-referrals
  { referrer: principal }
  { 
    total-referrals: uint,
    successful-referrals: uint,
    total-rewards-earned: uint,
  }
)

(define-map referral-relationships
  { referee: principal }
  {
    referrer: principal,
    reward-claimed: bool,
    referral-date: uint,
  }
)

(define-public (fund-referral-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set referral-reward-pool (+ (var-get referral-reward-pool) amount))
    (ok amount)
  )
)

(define-public (register-referral-code (code (string-ascii 8)))
  (begin
    (asserts! (is-none (map-get? referral-codes { code: code })) (err u110))
    (map-set referral-codes { code: code } { referrer: tx-sender })
    (map-set user-referrals { referrer: tx-sender } 
      (default-to { total-referrals: u0, successful-referrals: u0, total-rewards-earned: u0 }
        (map-get? user-referrals { referrer: tx-sender })))
    (ok true)
  )
)

(define-public (use-referral-code (code (string-ascii 8)))
  (let (
      (referrer-data (unwrap! (map-get? referral-codes { code: code }) (err u111)))
      (referrer (get referrer referrer-data))
      (existing-relationship (map-get? referral-relationships { referee: tx-sender }))
    )
    (asserts! (is-none existing-relationship) (err u112))
    (asserts! (not (is-eq referrer tx-sender)) (err u113))
    (map-set referral-relationships { referee: tx-sender } {
      referrer: referrer,
      reward-claimed: false,
      referral-date: stacks-block-height,
    })
    (let ((current-stats (unwrap-panic (map-get? user-referrals { referrer: referrer }))))
      (map-set user-referrals { referrer: referrer }
        (merge current-stats { total-referrals: (+ (get total-referrals current-stats) u1) })))
    (ok referrer)
  )
)

(define-public (claim-referral-rewards (referee principal))
  (let (
      (relationship (unwrap! (map-get? referral-relationships { referee: referee }) (err u114)))
      (referrer (get referrer relationship))
      (referee-loan (map-get? loans { borrower: referee }))
      (pool-balance (var-get referral-reward-pool))
      (referrer-reward (var-get referrer-reward-amount))
      (referee-reward (var-get referee-reward-amount))
      (total-needed (+ referrer-reward referee-reward))
    )
    (asserts! (not (get reward-claimed relationship)) (err u115))
    (asserts! (is-some referee-loan) ERR_NO_LOAN)
    (asserts! (get repaid (unwrap-panic referee-loan)) (err u116))
    (asserts! (>= pool-balance total-needed) ERR_INSUFFICIENT_FUNDS)
    
    (try! (as-contract (stx-transfer? referrer-reward tx-sender referrer)))
    (try! (as-contract (stx-transfer? referee-reward tx-sender referee)))
    
    (map-set referral-relationships { referee: referee }
      (merge relationship { reward-claimed: true }))
    
    (var-set referral-reward-pool (- pool-balance total-needed))
    
    (let ((referrer-stats (unwrap-panic (map-get? user-referrals { referrer: referrer }))))
      (map-set user-referrals { referrer: referrer }
        (merge referrer-stats { 
          successful-referrals: (+ (get successful-referrals referrer-stats) u1),
          total-rewards-earned: (+ (get total-rewards-earned referrer-stats) referrer-reward)
        })))
    (ok { referrer-reward: referrer-reward, referee-reward: referee-reward })
  )
)

(define-read-only (get-referral-stats (user principal))
  (map-get? user-referrals { referrer: user })
)

(define-read-only (get-referral-pool-balance)
  (var-get referral-reward-pool)
)

(define-map loan-renewals
  { borrower: principal }
  {
    renewal-count: uint,
    last-renewal-block: uint,
    original-amount: uint,
    total-fees-paid: uint,
  }
)

(define-public (request-loan-renewal)
  (let (
      (loan-data (unwrap! (map-get? loans { borrower: tx-sender }) ERR_NO_LOAN))
      (credit-data (map-get? user-credit-score { user: tx-sender }))
      (renewal-data (default-to {
        renewal-count: u0,
        last-renewal-block: u0,
        original-amount: u0,
        total-fees-paid: u0,
      } (map-get? loan-renewals { borrower: tx-sender })))
      (due-date (get due-date loan-data))
      (blocks-until-due (- due-date stacks-block-height))
      (credit-score (get score (unwrap! credit-data (ok u500))))
      (renewal-fee (calculate-renewal-fee credit-score (get renewal-count renewal-data)))
      (borrower-balance (stx-get-balance tx-sender))
    )
    (asserts! (not (get repaid loan-data)) ERR_ALREADY_REPAID)
    (asserts! (<= blocks-until-due (var-get renewal-window-blocks)) ERR_TOO_EARLY_TO_RENEW)
    (asserts! (< (get renewal-count renewal-data) (var-get max-renewals-per-loan)) ERR_MAX_RENEWALS_REACHED)
    (asserts! (>= credit-score CREDIT_SCORE_POOR) ERR_RENEWAL_NOT_ALLOWED)
    (asserts! (>= borrower-balance renewal-fee) ERR_RENEWAL_FEE_INSUFFICIENT)
    
    (try! (stx-transfer? renewal-fee tx-sender CONTRACT_OWNER))
    
    (map-set loans { borrower: tx-sender } (merge loan-data {
      due-date: (+ due-date (var-get loan-duration-blocks)),
    }))
    
    (map-set loan-renewals { borrower: tx-sender } {
      renewal-count: (+ (get renewal-count renewal-data) u1),
      last-renewal-block: stacks-block-height,
      original-amount: (get amount loan-data),
      total-fees-paid: (+ (get total-fees-paid renewal-data) renewal-fee),
    })
    
    (ok renewal-fee)
  )
)

(define-read-only (calculate-renewal-fee
    (credit-score uint)
    (renewal-count uint)
  )
  (let (
      (base-fee (var-get renewal-fee-base))
      (score-multiplier (if (>= credit-score CREDIT_SCORE_GOOD)
        u8000
        (if (>= credit-score CREDIT_SCORE_FAIR)
          u10000
          u12000
        )
      ))
      (renewal-penalty (+ u10000 (* renewal-count u2000)))
    )
    (/ (* base-fee score-multiplier renewal-penalty) u100000000)
  )
)

(define-read-only (is-renewal-eligible (borrower principal))
  (match (map-get? loans { borrower: borrower })
    loan-data (let (
        (renewal-data (map-get? loan-renewals { borrower: borrower }))
        (credit-data (map-get? user-credit-score { user: borrower }))
        (due-date (get due-date loan-data))
        (blocks-until-due (- due-date stacks-block-height))
        (renewal-count (get renewal-count (default-to { renewal-count: u0, last-renewal-block: u0, original-amount: u0, total-fees-paid: u0 } renewal-data)))
        (credit-score (get score (default-to { score: u500, total-loans: u0, successful-repayments: u0, late-payments: u0, defaults: u0, last-updated: u0 } credit-data)))
      )
      (and
        (not (get repaid loan-data))
        (<= blocks-until-due (var-get renewal-window-blocks))
        (< renewal-count (var-get max-renewals-per-loan))
        (>= credit-score CREDIT_SCORE_POOR)
      )
    )
    false
  )
)

(define-read-only (get-renewal-details (borrower principal))
  (map-get? loan-renewals { borrower: borrower })
)

(define-map loan-insurance
  { borrower: principal }
  {
    insured: bool,
    premium-paid: uint,
    claim-filed: bool,
    claim-amount: uint,
  }
)

(define-map insurance-claims
  { borrower: principal }
  {
    verified-by: (optional principal),
    claim-reason: (string-ascii 100),
    verification-date: uint,
    approved: bool,
  }
)

(define-public (purchase-loan-insurance)
  (let (
      (loan-data (unwrap! (map-get? loans { borrower: tx-sender }) ERR_NO_LOAN))
      (loan-amount (get amount loan-data))
      (premium (/ (* loan-amount (var-get insurance-premium-rate)) u10000))
      (borrower-balance (stx-get-balance tx-sender))
    )
    (asserts! (not (get repaid loan-data)) ERR_ALREADY_REPAID)
    (asserts! (>= borrower-balance premium) ERR_INSUFFICIENT_FUNDS)
    
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    (var-set insurance-pool-balance (+ (var-get insurance-pool-balance) premium))
    
    (ok (map-set loan-insurance { borrower: tx-sender } {
      insured: true,
      premium-paid: premium,
      claim-filed: false,
      claim-amount: u0,
    }))
  )
)

(define-public (file-insurance-claim (reason (string-ascii 100)))
  (let (
      (insurance-data (unwrap! (map-get? loan-insurance { borrower: tx-sender }) ERR_NOT_INSURED))
      (loan-data (unwrap! (map-get? loans { borrower: tx-sender }) ERR_NO_LOAN))
    )
    (asserts! (get insured insurance-data) ERR_NOT_INSURED)
    (asserts! (not (get claim-filed insurance-data)) ERR_CLAIM_ALREADY_FILED)
    (asserts! (not (get repaid loan-data)) ERR_ALREADY_REPAID)
    
    (map-set insurance-claims { borrower: tx-sender } {
      verified-by: none,
      claim-reason: reason,
      verification-date: u0,
      approved: false,
    })
    
    (ok (map-set loan-insurance { borrower: tx-sender }
      (merge insurance-data { claim-filed: true })))
  )
)

(define-public (verify-insurance-claim (borrower principal) (approve bool))
  (let (
      (verifier-data (map-get? income-verifiers { verifier: tx-sender }))
      (claim-data (unwrap! (map-get? insurance-claims { borrower: borrower }) (err u304)))
    )
    (asserts! (is-some verifier-data) ERR_UNAUTHORIZED)
    (asserts! (get authorized (unwrap-panic verifier-data)) ERR_UNAUTHORIZED)
    
    (ok (map-set insurance-claims { borrower: borrower } {
      verified-by: (some tx-sender),
      claim-reason: (get claim-reason claim-data),
      verification-date: stacks-block-height,
      approved: approve,
    }))
  )
)

(define-public (process-insurance-payout)
  (let (
      (insurance-data (unwrap! (map-get? loan-insurance { borrower: tx-sender }) ERR_NOT_INSURED))
      (claim-data (unwrap! (map-get? insurance-claims { borrower: tx-sender }) ERR_CLAIM_NOT_VERIFIED))
      (loan-data (unwrap! (map-get? loans { borrower: tx-sender }) ERR_NO_LOAN))
      (loan-amount (get amount loan-data))
      (payout (/ (* loan-amount (var-get max-claim-percentage)) u10000))
      (pool-balance (var-get insurance-pool-balance))
    )
    (asserts! (get approved claim-data) ERR_CLAIM_NOT_VERIFIED)
    (asserts! (>= pool-balance payout) ERR_INSURANCE_POOL_DEPLETED)
    
    (try! (as-contract (stx-transfer? payout tx-sender tx-sender)))
    (var-set insurance-pool-balance (- pool-balance payout))
    
    (ok (map-set loan-insurance { borrower: tx-sender }
      (merge insurance-data { claim-amount: payout })))
  )
)

(define-read-only (get-insurance-details (borrower principal))
  (map-get? loan-insurance { borrower: borrower })
)

(define-read-only (get-claim-status (borrower principal))
  (map-get? insurance-claims { borrower: borrower })
)

(define-read-only (get-insurance-pool-stats)
  {
    pool-balance: (var-get insurance-pool-balance),
    premium-rate: (var-get insurance-premium-rate),
    max-claim-percentage: (var-get max-claim-percentage),
  }
)

(define-map early-repayment-history
  { borrower: principal }
  {
    total-early-repayments: uint,
    total-discount-earned: uint,
    last-early-repayment: uint,
  }
)

(define-public (repay-loan-early)
  (let (
      (loan-data (unwrap! (map-get? loans { borrower: tx-sender }) ERR_NO_LOAN))
      (principal-amount (get amount loan-data))
      (due-date (get due-date loan-data))
      (created-at (get created-at loan-data))
      (blocks-remaining (- due-date stacks-block-height))
      (total-duration (- due-date created-at))
      (base-interest (/ (* principal-amount (get interest-rate loan-data)) u10000))
      (discount (calculate-early-repayment-discount blocks-remaining total-duration base-interest))
      (adjusted-interest (- base-interest discount))
      (total-repayment (+ principal-amount adjusted-interest))
      (platform-fee (/ (* adjusted-interest (var-get platform-fee-rate)) u10000))
      (history (default-to {
        total-early-repayments: u0,
        total-discount-earned: u0,
        last-early-repayment: u0,
      } (map-get? early-repayment-history { borrower: tx-sender })))
    )
    (asserts! (not (get repaid loan-data)) ERR_ALREADY_REPAID)
    (asserts! (> blocks-remaining (var-get early-repayment-threshold-blocks)) ERR_NOT_EARLY)
    (asserts! (>= (stx-get-balance tx-sender) total-repayment) ERR_INSUFFICIENT_FUNDS)
    
    (try! (stx-transfer? (- total-repayment platform-fee) tx-sender (as-contract tx-sender)))
    (try! (stx-transfer? platform-fee tx-sender CONTRACT_OWNER))
    
    (map-set loans { borrower: tx-sender } (merge loan-data { repaid: true }))
    (map-set early-repayment-history { borrower: tx-sender } {
      total-early-repayments: (+ (get total-early-repayments history) u1),
      total-discount-earned: (+ (get total-discount-earned history) discount),
      last-early-repayment: stacks-block-height,
    })
    
    (ok { total-paid: total-repayment, discount-saved: discount })
  )
)

(define-read-only (calculate-early-repayment-discount
    (blocks-remaining uint)
    (total-duration uint)
    (base-interest uint)
  )
  (let (
      (early-percentage (/ (* blocks-remaining u10000) total-duration))
      (discount-rate (var-get early-repayment-discount-rate))
    )
    (/ (* (* base-interest early-percentage) discount-rate) u100000000)
  )
)

(define-read-only (get-early-repayment-stats (borrower principal))
  (map-get? early-repayment-history { borrower: borrower })
)

(define-public (update-early-repayment-settings
    (discount-rate uint)
    (threshold-blocks uint)
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set early-repayment-discount-rate discount-rate)
    (var-set early-repayment-threshold-blocks threshold-blocks)
    (ok true)
  )
)