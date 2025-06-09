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

(define-data-var total-loans-issued uint u0)
(define-data-var total-amount-loaned uint u0)
(define-data-var platform-fee-rate uint u500)
(define-data-var max-loan-to-income-ratio uint u3000)
(define-data-var loan-duration-blocks uint u2016)

(define-map loans
  { borrower: principal }
  {
    amount: uint,
    due-date: uint,
    interest-rate: uint,
    repaid: bool,
    income-verified: uint,
    created-at: uint
  }
)

(define-map user-income
  { user: principal }
  {
    monthly-income: uint,
    last-updated: uint,
    verification-count: uint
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
(define-read-only (min-uint (a uint) (b uint))
  (if (<= a b) a b)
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

(define-public (verify-income (user principal) (monthly-income uint))
  (let (
    (verifier-data (map-get? income-verifiers { verifier: tx-sender }))
    (current-data (default-to 
      { monthly-income: u0, last-updated: u0, verification-count: u0 }
      (map-get? user-income { user: user })
    ))
  )
    (asserts! (is-some verifier-data) ERR_UNAUTHORIZED)
    (asserts! (get authorized (unwrap-panic verifier-data)) ERR_UNAUTHORIZED)
    (asserts! (> monthly-income u0) ERR_INVALID_INCOME)
    (ok (map-set user-income 
      { user: user }
      {
        monthly-income: monthly-income,
        last-updated: stacks-block-height,
        verification-count: (+ (get verification-count current-data) u1)
      }
    ))
  )
)

(define-public (provide-liquidity)
  (let (
    (amount (stx-get-balance tx-sender))
    (current-pool (default-to u0 (get amount (map-get? loan-pool { provider: tx-sender }))))
  )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (ok (map-set loan-pool 
      { provider: tx-sender }
      { amount: (+ current-pool amount) }
    ))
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
    (ok (map-set loan-pool 
      { provider: tx-sender }
      { amount: (- current-pool amount) }
    ))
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
    (map-set loans
      { borrower: tx-sender }
      {
        amount: amount,
        due-date: (+ stacks-block-height (var-get loan-duration-blocks)),
        interest-rate: interest-rate,
        repaid: false,
        income-verified: monthly-income,
        created-at: stacks-block-height
      }
    )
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
    (try! (stx-transfer? (- total-repayment platform-fee) tx-sender (as-contract tx-sender)))
    (try! (stx-transfer? platform-fee tx-sender CONTRACT_OWNER))
    (map-set loans
      { borrower: tx-sender }
      (merge loan-data { repaid: true })
    )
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
    (map-set loans
      { borrower: borrower }
      (merge loan-data { repaid: true })
    )
    (ok true)
  )
)

(define-public (update-platform-settings (fee-rate uint) (max-ratio uint) (duration uint))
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
    loan-duration: (var-get loan-duration-blocks)
  }
)

(define-read-only (calculate-interest-rate (monthly-income uint) (loan-amount uint))
  (let (
    (base-rate u1000)
    (risk-multiplier (/ (* loan-amount u1000) monthly-income))
  )
    (+ base-rate (min-uint risk-multiplier u2000))
  )
)

(define-read-only (get-max-loan-amount (user principal))
  (match (map-get? user-income { user: user })
    income-data (/ (* (get monthly-income income-data) (var-get max-loan-to-income-ratio)) u10000)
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
