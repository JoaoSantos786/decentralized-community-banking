;; Community Finance Manager
;; Manages community banking services including member management, lending, and savings programs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-loan-active (err u106))
(define-constant err-invalid-status (err u107))

;; Loan status
(define-constant status-pending u1)
(define-constant status-approved u2)
(define-constant status-active u3)
(define-constant status-repaid u4)
(define-constant status-defaulted u5)

;; Data Variables
(define-data-var member-count uint u0)
(define-data-var loan-count uint u0)
(define-data-var savings-pool uint u0)
(define-data-var total-loans-issued uint u0)
(define-data-var education-program-count uint u0)

;; Data Maps
(define-map members
  principal
  {
    credit-score: uint,
    total-savings: uint,
    active-loan: (optional uint),
    loans-repaid: uint,
    loans-defaulted: uint,
    member-since: uint,
    education-completed: uint
  }
)

(define-map loans
  uint
  {
    borrower: principal,
    amount: uint,
    interest-rate: uint,
    term-blocks: uint,
    amount-repaid: uint,
    status: uint,
    approved-by: (optional principal),
    issued-at: uint,
    due-at: uint
  }
)

(define-map savings-accounts
  principal
  {
    balance: uint,
    interest-earned: uint,
    last-deposit: uint,
    withdrawals: uint
  }
)

(define-map education-programs
  uint
  {
    title: (string-ascii 100),
    description: (string-ascii 200),
    credits: uint,
    is-active: bool
  }
)

(define-map program-completions
  { member: principal, program-id: uint }
  uint
)

(define-map loan-approvers principal bool)

;; Private Functions
(define-private (is-member (user principal))
  (is-some (map-get? members user))
)

(define-private (is-approver (user principal))
  (default-to false (map-get? loan-approvers user))
)

(define-private (calculate-credit-score (loans-repaid uint) (loans-defaulted uint) (education-credits uint))
  (let
    (
      (base-score u500)
      (repay-bonus (* loans-repaid u50))
      (default-penalty (* loans-defaulted u100))
      (education-bonus (* education-credits u10))
    )
    (+ (+ base-score repay-bonus education-bonus) (if (> default-penalty base-score) u0 (- base-score default-penalty)))
  )
)

;; Public Functions - Member Management
(define-public (register-member)
  (begin
    (asserts! (not (is-member tx-sender)) err-already-exists)
    
    (map-set members tx-sender {
      credit-score: u500,
      total-savings: u0,
      active-loan: none,
      loans-repaid: u0,
      loans-defaulted: u0,
      member-since: stacks-block-height,
      education-completed: u0
    })
    
    (map-set savings-accounts tx-sender {
      balance: u0,
      interest-earned: u0,
      last-deposit: stacks-block-height,
      withdrawals: u0
    })
    
    (var-set member-count (+ (var-get member-count) u1))
    (ok true)
  )
)

(define-public (add-approver (approver principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set loan-approvers approver true)
    (ok true)
  )
)

;; Public Functions - Savings Management
(define-public (deposit-savings (amount uint))
  (let
    (
      (member-data (unwrap! (map-get? members tx-sender) err-not-found))
      (savings-data (unwrap! (map-get? savings-accounts tx-sender) err-not-found))
    )
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set savings-accounts tx-sender (merge savings-data {
      balance: (+ (get balance savings-data) amount),
      last-deposit: stacks-block-height
    }))
    
    (map-set members tx-sender (merge member-data {
      total-savings: (+ (get total-savings member-data) amount)
    }))
    
    (var-set savings-pool (+ (var-get savings-pool) amount))
    (ok true)
  )
)

(define-public (withdraw-savings (amount uint))
  (let
    (
      (savings-data (unwrap! (map-get? savings-accounts tx-sender) err-not-found))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= (get balance savings-data) amount) err-insufficient-funds)
    
    (map-set savings-accounts tx-sender (merge savings-data {
      balance: (- (get balance savings-data) amount),
      withdrawals: (+ (get withdrawals savings-data) u1)
    }))
    
    (var-set savings-pool (- (var-get savings-pool) amount))
    (ok true)
  )
)

;; Public Functions - Loan Management
(define-public (apply-for-loan (amount uint) (term-blocks uint))
  (let
    (
      (member-data (unwrap! (map-get? members tx-sender) err-not-found))
      (new-loan-id (+ (var-get loan-count) u1))
      (interest-rate (if (>= (get credit-score member-data) u700) u5 u10))
    )
    (asserts! (is-none (get active-loan member-data)) err-loan-active)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= (var-get savings-pool) amount) err-insufficient-funds)
    
    (map-set loans new-loan-id {
      borrower: tx-sender,
      amount: amount,
      interest-rate: interest-rate,
      term-blocks: term-blocks,
      amount-repaid: u0,
      status: status-pending,
      approved-by: none,
      issued-at: u0,
      due-at: u0
    })
    
    (map-set members tx-sender (merge member-data {
      active-loan: (some new-loan-id)
    }))
    
    (var-set loan-count new-loan-id)
    (ok new-loan-id)
  )
)

(define-public (approve-loan (loan-id uint))
  (let
    (
      (loan-data (unwrap! (map-get? loans loan-id) err-not-found))
      (due-block (+ stacks-block-height (get term-blocks loan-data)))
    )
    (asserts! (is-approver tx-sender) err-unauthorized)
    (asserts! (is-eq (get status loan-data) status-pending) err-invalid-status)
    
    (map-set loans loan-id (merge loan-data {
      status: status-active,
      approved-by: (some tx-sender),
      issued-at: stacks-block-height,
      due-at: due-block
    }))
    
    (var-set savings-pool (- (var-get savings-pool) (get amount loan-data)))
    (var-set total-loans-issued (+ (var-get total-loans-issued) (get amount loan-data)))
    (ok true)
  )
)

(define-public (repay-loan (loan-id uint) (amount uint))
  (let
    (
      (loan-data (unwrap! (map-get? loans loan-id) err-not-found))
      (member-data (unwrap! (map-get? members tx-sender) err-not-found))
      (total-due (+ (get amount loan-data) (/ (* (get amount loan-data) (get interest-rate loan-data)) u100)))
      (new-repaid (+ (get amount-repaid loan-data) amount))
      (fully-repaid (>= new-repaid total-due))
    )
    (asserts! (is-eq (get borrower loan-data) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status loan-data) status-active) err-invalid-status)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set loans loan-id (merge loan-data {
      amount-repaid: new-repaid,
      status: (if fully-repaid status-repaid status-active)
    }))
    
    (if fully-repaid
      (let
        (
          (new-credit-score (calculate-credit-score
            (+ (get loans-repaid member-data) u1)
            (get loans-defaulted member-data)
            (get education-completed member-data)
          ))
        )
        (map-set members tx-sender (merge member-data {
          active-loan: none,
          loans-repaid: (+ (get loans-repaid member-data) u1),
          credit-score: new-credit-score
        }))
      )
      true
    )
    
    (var-set savings-pool (+ (var-get savings-pool) amount))
    (ok fully-repaid)
  )
)

;; Public Functions - Education Programs
(define-public (create-education-program
    (title (string-ascii 100))
    (description (string-ascii 200))
    (credits uint)
  )
  (let
    (
      (new-program-id (+ (var-get education-program-count) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set education-programs new-program-id {
      title: title,
      description: description,
      credits: credits,
      is-active: true
    })
    
    (var-set education-program-count new-program-id)
    (ok new-program-id)
  )
)

(define-public (complete-education-program (program-id uint))
  (let
    (
      (member-data (unwrap! (map-get? members tx-sender) err-not-found))
      (program (unwrap! (map-get? education-programs program-id) err-not-found))
      (new-credits (+ (get education-completed member-data) (get credits program)))
      (new-credit-score (calculate-credit-score
        (get loans-repaid member-data)
        (get loans-defaulted member-data)
        new-credits
      ))
    )
    (asserts! (get is-active program) err-invalid-status)
    
    (map-set program-completions { member: tx-sender, program-id: program-id } stacks-block-height)
    
    (map-set members tx-sender (merge member-data {
      education-completed: new-credits,
      credit-score: new-credit-score
    }))
    
    (ok new-credit-score)
  )
)

;; Read-Only Functions
(define-read-only (get-member (member principal))
  (map-get? members member)
)

(define-read-only (get-loan (loan-id uint))
  (map-get? loans loan-id)
)

(define-read-only (get-savings-account (member principal))
  (map-get? savings-accounts member)
)

(define-read-only (get-education-program (program-id uint))
  (map-get? education-programs program-id)
)

(define-read-only (get-program-completion (member principal) (program-id uint))
  (map-get? program-completions { member: member, program-id: program-id })
)

(define-read-only (get-total-members)
  (var-get member-count)
)

(define-read-only (get-savings-pool)
  (var-get savings-pool)
)

(define-read-only (get-total-loans-issued)
  (var-get total-loans-issued)
)

(define-read-only (get-contract-owner)
  contract-owner
)

;; title: community-finance-manager
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

