;; Credit Union Manager Contract
;; Manages member deposits, peer loans, dividends, governance voting, and reserve requirements

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-loan-active (err u106))
(define-constant err-not-member (err u107))
(define-constant err-already-voted (err u108))

;; Data Variables
(define-data-var total-members uint u0)
(define-data-var total-deposits uint u0)
(define-data-var total-loans uint u0)
(define-data-var total-reserves uint u0)
(define-data-var reserve-requirement-percent uint u10)
(define-data-var next-loan-id uint u1)
(define-data-var next-proposal-id uint u1)

;; Member accounts
(define-map members
  { member: principal }
  {
    active: bool,
    join-date: uint,
    deposit-balance: uint,
    shares: uint,
    total-borrowed: uint,
    total-repaid: uint
  }
)

;; Loan records
(define-map loans
  { loan-id: uint }
  {
    borrower: principal,
    lender: principal,
    principal-amount: uint,
    interest-rate: uint,
    outstanding-balance: uint,
    start-date: uint,
    maturity-date: uint,
    status: (string-ascii 20),
    collateral: uint
  }
)

;; Dividend tracking
(define-map dividends
  { member: principal, period: uint }
  {
    amount: uint,
    claimed: bool,
    calculation-date: uint
  }
)

;; Governance proposals
(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    description: (string-ascii 256),
    votes-for: uint,
    votes-against: uint,
    submission-date: uint,
    voting-deadline: uint,
    executed: bool,
    proposal-type: (string-ascii 50)
  }
)

;; Vote tracking
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, voted-at: uint }
)

;; Transaction history
(define-map transactions
  { tx-id: uint }
  {
    member: principal,
    tx-type: (string-ascii 20),
    amount: uint,
    timestamp: uint,
    reference: uint
  }
)

(define-data-var next-tx-id uint u1)

;; Read-only functions

(define-read-only (get-member-info (member principal))
  (ok (map-get? members { member: member }))
)

(define-read-only (get-loan-info (loan-id uint))
  (ok (map-get? loans { loan-id: loan-id }))
)

(define-read-only (get-dividend-info (member principal) (period uint))
  (ok (map-get? dividends { member: member, period: period }))
)

(define-read-only (get-proposal-info (proposal-id uint))
  (ok (map-get? proposals { proposal-id: proposal-id }))
)

(define-read-only (get-vote-record (proposal-id uint) (voter principal))
  (ok (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-total-members)
  (ok (var-get total-members))
)

(define-read-only (get-total-deposits)
  (ok (var-get total-deposits))
)

(define-read-only (get-total-reserves)
  (ok (var-get total-reserves))
)

(define-read-only (get-reserve-requirement)
  (ok (var-get reserve-requirement-percent))
)

;; Private helper functions

(define-private (is-member (member principal))
  (match (map-get? members { member: member })
    member-data (get active member-data)
    false
  )
)

(define-private (record-transaction (member principal) (tx-type (string-ascii 20)) (amount uint) (reference uint))
  (let
    (
      (tx-id (var-get next-tx-id))
    )
    (map-set transactions
      { tx-id: tx-id }
      {
        member: member,
        tx-type: tx-type,
        amount: amount,
        timestamp: stacks-block-height,
        reference: reference
      }
    )
    (var-set next-tx-id (+ tx-id u1))
    tx-id
  )
)

;; Public functions

;; Register new member
(define-public (register-member)
  (let
    (
      (member tx-sender)
    )
    (asserts! (is-none (map-get? members { member: member })) err-already-exists)
    (map-set members
      { member: member }
      {
        active: true,
        join-date: stacks-block-height,
        deposit-balance: u0,
        shares: u1,
        total-borrowed: u0,
        total-repaid: u0
      }
    )
    (var-set total-members (+ (var-get total-members) u1))
    (ok true)
  )
)

;; Make deposit
(define-public (make-deposit (amount uint))
  (let
    (
      (member tx-sender)
      (member-data (unwrap! (map-get? members { member: member }) err-not-member))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (map-set members
      { member: member }
      (merge member-data { deposit-balance: (+ (get deposit-balance member-data) amount) })
    )
    (var-set total-deposits (+ (var-get total-deposits) amount))
    (record-transaction member "deposit" amount u0)
    (ok true)
  )
)

;; Withdraw funds
(define-public (withdraw (amount uint))
  (let
    (
      (member tx-sender)
      (member-data (unwrap! (map-get? members { member: member }) err-not-member))
    )
    (asserts! (>= (get deposit-balance member-data) amount) err-insufficient-funds)
    (map-set members
      { member: member }
      (merge member-data { deposit-balance: (- (get deposit-balance member-data) amount) })
    )
    (var-set total-deposits (- (var-get total-deposits) amount))
    (record-transaction member "withdrawal" amount u0)
    (ok true)
  )
)

;; Request peer loan
(define-public (request-loan (lender principal) (amount uint) (interest-rate uint) (duration uint) (collateral uint))
  (let
    (
      (borrower tx-sender)
      (loan-id (var-get next-loan-id))
      (borrower-data (unwrap! (map-get? members { member: borrower }) err-not-member))
      (lender-data (unwrap! (map-get? members { member: lender }) err-not-member))
    )
    (asserts! (is-member borrower) err-not-member)
    (asserts! (is-member lender) err-not-member)
    (asserts! (>= (get deposit-balance lender-data) amount) err-insufficient-funds)
    (map-set loans
      { loan-id: loan-id }
      {
        borrower: borrower,
        lender: lender,
        principal-amount: amount,
        interest-rate: interest-rate,
        outstanding-balance: amount,
        start-date: stacks-block-height,
        maturity-date: (+ stacks-block-height duration),
        status: "pending",
        collateral: collateral
      }
    )
    (var-set next-loan-id (+ loan-id u1))
    (ok loan-id)
  )
)

;; Approve and disburse loan
(define-public (approve-loan (loan-id uint))
  (let
    (
      (loan (unwrap! (map-get? loans { loan-id: loan-id }) err-not-found))
      (lender-data (unwrap! (map-get? members { member: (get lender loan) }) err-not-member))
      (borrower-data (unwrap! (map-get? members { member: (get borrower loan) }) err-not-member))
    )
    (asserts! (is-eq tx-sender (get lender loan)) err-unauthorized)
    (asserts! (is-eq (get status loan) "pending") err-loan-active)
    ;; Deduct from lender
    (map-set members
      { member: (get lender loan) }
      (merge lender-data { deposit-balance: (- (get deposit-balance lender-data) (get principal-amount loan)) })
    )
    ;; Credit to borrower
    (map-set members
      { member: (get borrower loan) }
      (merge borrower-data 
        { 
          deposit-balance: (+ (get deposit-balance borrower-data) (get principal-amount loan)),
          total-borrowed: (+ (get total-borrowed borrower-data) (get principal-amount loan))
        }
      )
    )
    ;; Update loan status
    (map-set loans
      { loan-id: loan-id }
      (merge loan { status: "active" })
    )
    (var-set total-loans (+ (var-get total-loans) u1))
    (record-transaction (get borrower loan) "loan-disbursed" (get principal-amount loan) loan-id)
    (ok true)
  )
)

;; Make loan repayment
(define-public (make-repayment (loan-id uint) (amount uint))
  (let
    (
      (loan (unwrap! (map-get? loans { loan-id: loan-id }) err-not-found))
      (borrower-data (unwrap! (map-get? members { member: (get borrower loan) }) err-not-member))
      (lender-data (unwrap! (map-get? members { member: (get lender loan) }) err-not-member))
    )
    (asserts! (is-eq tx-sender (get borrower loan)) err-unauthorized)
    (asserts! (is-eq (get status loan) "active") err-not-found)
    (asserts! (>= (get deposit-balance borrower-data) amount) err-insufficient-funds)
    ;; Deduct from borrower
    (map-set members
      { member: (get borrower loan) }
      (merge borrower-data 
        { 
          deposit-balance: (- (get deposit-balance borrower-data) amount),
          total-repaid: (+ (get total-repaid borrower-data) amount)
        }
      )
    )
    ;; Credit to lender
    (map-set members
      { member: (get lender loan) }
      (merge lender-data { deposit-balance: (+ (get deposit-balance lender-data) amount) })
    )
    ;; Update loan balance
    (let
      (
        (new-balance (if (>= amount (get outstanding-balance loan)) u0 (- (get outstanding-balance loan) amount)))
      )
      (map-set loans
        { loan-id: loan-id }
        (merge loan 
          { 
            outstanding-balance: new-balance,
            status: (if (is-eq new-balance u0) "repaid" "active")
          }
        )
      )
    )
    (record-transaction (get borrower loan) "repayment" amount loan-id)
    (ok true)
  )
)

;; Distribute dividends
(define-public (distribute-dividends (member principal) (period uint) (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-member member) err-not-member)
    (map-set dividends
      { member: member, period: period }
      {
        amount: amount,
        claimed: false,
        calculation-date: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Claim dividends
(define-public (claim-dividends (period uint))
  (let
    (
      (member tx-sender)
      (dividend (unwrap! (map-get? dividends { member: member, period: period }) err-not-found))
      (member-data (unwrap! (map-get? members { member: member }) err-not-member))
    )
    (asserts! (not (get claimed dividend)) err-already-exists)
    (map-set dividends
      { member: member, period: period }
      (merge dividend { claimed: true })
    )
    (map-set members
      { member: member }
      (merge member-data { deposit-balance: (+ (get deposit-balance member-data) (get amount dividend)) })
    )
    (record-transaction member "dividend" (get amount dividend) period)
    (ok true)
  )
)

;; Submit governance proposal
(define-public (submit-proposal (description (string-ascii 256)) (proposal-type (string-ascii 50)) (voting-duration uint))
  (let
    (
      (proposer tx-sender)
      (proposal-id (var-get next-proposal-id))
    )
    (asserts! (is-member proposer) err-not-member)
    (map-set proposals
      { proposal-id: proposal-id }
      {
        proposer: proposer,
        description: description,
        votes-for: u0,
        votes-against: u0,
        submission-date: stacks-block-height,
        voting-deadline: (+ stacks-block-height voting-duration),
        executed: false,
        proposal-type: proposal-type
      }
    )
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Cast vote on proposal
(define-public (cast-vote (proposal-id uint) (vote-for bool))
  (let
    (
      (voter tx-sender)
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
    )
    (asserts! (is-member voter) err-not-member)
    (asserts! (<= stacks-block-height (get voting-deadline proposal)) err-unauthorized)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: voter })) err-already-voted)
    (map-set votes
      { proposal-id: proposal-id, voter: voter }
      { vote: vote-for, voted-at: stacks-block-height }
    )
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal
        {
          votes-for: (if vote-for (+ (get votes-for proposal) u1) (get votes-for proposal)),
          votes-against: (if vote-for (get votes-against proposal) (+ (get votes-against proposal) u1))
        }
      )
    )
    (ok true)
  )
)

;; Maintain reserve requirements
(define-public (update-reserves (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set total-reserves (+ (var-get total-reserves) amount))
    (ok true)
  )
)

;; Update reserve requirement percentage
(define-public (set-reserve-requirement (new-percent uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-percent u100) err-invalid-amount)
    (var-set reserve-requirement-percent new-percent)
    (ok true)
  )
)

;; title: credit-union-manager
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

