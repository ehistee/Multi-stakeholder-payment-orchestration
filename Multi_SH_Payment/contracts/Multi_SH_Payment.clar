;; Multi-Stakeholder Payment Orchestration Contract
;; This contract manages payment distribution among multiple stakeholders

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-INVALID-PERCENTAGE (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-PAYMENT-FAILED (err u104))
(define-constant ERR-INVALID-STAKEHOLDER (err u105))
(define-constant ERR-ALREADY-EXISTS (err u106))
(define-constant ERR-INVALID-AMOUNT (err u107))
(define-constant ERR-SCHEME-INACTIVE (err u108))
(define-constant ERR-ALREADY-CLAIMED (err u109))
(define-constant ERR-ZERO-AMOUNT (err u110))

;; Data Variables
(define-data-var contract-active bool true)
(define-data-var scheme-id-nonce uint u0)
(define-data-var payment-id-nonce uint u0)
(define-data-var global-counter uint u0)

;; Data Maps
;; Payment schemes: scheme-id -> {name, active}
(define-map payment-schemes 
  { scheme-id: uint }
  {
    name: (string-ascii 50),
    active: bool,
    total-percentage: uint,
    created-by: principal,
    creation-counter: uint
  })

;; Stakeholders in each scheme: {scheme-id, stakeholder} -> percentage
(define-map scheme-stakeholders
  { scheme-id: uint, stakeholder: principal }
  { 
    percentage: uint, 
    addition-counter: uint 
  })

;; Payment history: payment-id -> payment details
(define-map payment-history
  { payment-id: uint }
  {
    scheme-id: uint,
    total-amount: uint,
    payer: principal,
    execution-counter: uint,
    status: (string-ascii 20)
  })

;; Individual payment distributions: {payment-id, stakeholder} -> amount
(define-map payment-distributions
  { payment-id: uint, stakeholder: principal }
  { 
    amount: uint, 
    claimed: bool,
    distribution-counter: uint
  })

;; Stakeholder balances for unclaimed payments
(define-map stakeholder-balances
  { stakeholder: principal }
  { total-unclaimed: uint })

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER))

(define-private (get-next-scheme-id)
  (let ((current-id (var-get scheme-id-nonce)))
    (var-set scheme-id-nonce (+ current-id u1))
    current-id))

(define-private (get-next-payment-id)
  (let ((current-id (var-get payment-id-nonce)))
    (var-set payment-id-nonce (+ current-id u1))
    current-id))

(define-private (increment-global-counter)
  (let ((current-counter (var-get global-counter)))
    (var-set global-counter (+ current-counter u1))
    current-counter))

(define-private (calculate-distribution (total-amount uint) (percentage uint))
  (/ (* total-amount percentage) u100))

;; Public Functions

;; Create a new payment scheme
(define-public (create-payment-scheme (name (string-ascii 50)))
  (if (and (is-contract-owner) (var-get contract-active))
    (let ((scheme-id (get-next-scheme-id))
          (counter (increment-global-counter)))
      (begin
        (map-set payment-schemes
          { scheme-id: scheme-id }
          {
            name: name,
            active: true,
            total-percentage: u0,
            created-by: tx-sender,
            creation-counter: counter
          })
        (ok scheme-id)))
    ERR-OWNER-ONLY))

;; Add stakeholder to a payment scheme
(define-public (add-stakeholder (scheme-id uint) (stakeholder principal) (percentage uint))
  (let ((scheme-option (map-get? payment-schemes { scheme-id: scheme-id })))
    (if (and (is-some scheme-option) (is-contract-owner) (var-get contract-active))
      (let ((scheme (unwrap! scheme-option ERR-NOT-FOUND))
            (current-total (get total-percentage scheme))
            (new-total (+ current-total percentage))
            (counter (increment-global-counter)))
        (if (and (<= new-total u100) (> percentage u0))
          (let ((existing-stakeholder (map-get? scheme-stakeholders { scheme-id: scheme-id, stakeholder: stakeholder })))
            (if (is-none existing-stakeholder)
              (begin
                (map-set scheme-stakeholders
                  { scheme-id: scheme-id, stakeholder: stakeholder }
                  { 
                    percentage: percentage, 
                    addition-counter: counter 
                  })
                (map-set payment-schemes
                  { scheme-id: scheme-id }
                  (merge scheme { total-percentage: new-total }))
                (ok true))
              ERR-ALREADY-EXISTS))
          ERR-INVALID-PERCENTAGE))
      (if (is-none scheme-option) ERR-NOT-FOUND ERR-OWNER-ONLY))))

;; Remove stakeholder from a payment scheme
(define-public (remove-stakeholder (scheme-id uint) (stakeholder principal))
  (let ((scheme-option (map-get? payment-schemes { scheme-id: scheme-id }))
        (stakeholder-option (map-get? scheme-stakeholders { scheme-id: scheme-id, stakeholder: stakeholder })))
    (if (and (is-some scheme-option) (is-some stakeholder-option) (is-contract-owner))
      (let ((scheme (unwrap! scheme-option ERR-NOT-FOUND))
            (stakeholder-info (unwrap! stakeholder-option ERR-INVALID-STAKEHOLDER))
            (stakeholder-percentage (get percentage stakeholder-info))
            (new-total (- (get total-percentage scheme) stakeholder-percentage)))
        (begin
          (map-delete scheme-stakeholders { scheme-id: scheme-id, stakeholder: stakeholder })
          (map-set payment-schemes
            { scheme-id: scheme-id }
            (merge scheme { total-percentage: new-total }))
          (ok true)))
      (if (is-none scheme-option) ERR-NOT-FOUND
        (if (is-none stakeholder-option) ERR-INVALID-STAKEHOLDER ERR-OWNER-ONLY)))))

;; Update stakeholder percentage
(define-public (update-stakeholder-percentage (scheme-id uint) (stakeholder principal) (new-percentage uint))
  (let ((scheme-option (map-get? payment-schemes { scheme-id: scheme-id }))
        (stakeholder-option (map-get? scheme-stakeholders { scheme-id: scheme-id, stakeholder: stakeholder })))
    (if (and (is-some scheme-option) (is-some stakeholder-option) (is-contract-owner) (> new-percentage u0))
      (let ((scheme (unwrap! scheme-option ERR-NOT-FOUND))
            (stakeholder-info (unwrap! stakeholder-option ERR-INVALID-STAKEHOLDER))
            (old-percentage (get percentage stakeholder-info))
            (current-total (get total-percentage scheme))
            (new-total (+ (- current-total old-percentage) new-percentage)))
        (if (<= new-total u100)
          (begin
            (map-set scheme-stakeholders
              { scheme-id: scheme-id, stakeholder: stakeholder }
              (merge stakeholder-info { percentage: new-percentage }))
            (map-set payment-schemes
              { scheme-id: scheme-id }
              (merge scheme { total-percentage: new-total }))
            (ok true))
          ERR-INVALID-PERCENTAGE))
      (if (is-none scheme-option) ERR-NOT-FOUND
        (if (is-none stakeholder-option) ERR-INVALID-STAKEHOLDER ERR-OWNER-ONLY)))))

;; Execute payment distribution
(define-public (execute-payment (scheme-id uint) (amount uint))
  (let ((scheme-option (map-get? payment-schemes { scheme-id: scheme-id })))
    (if (and (is-some scheme-option) (> amount u0) (var-get contract-active))
      (let ((scheme (unwrap! scheme-option ERR-NOT-FOUND))
            (payment-id (get-next-payment-id))
            (counter (increment-global-counter)))
        (if (and (get active scheme) (> (get total-percentage scheme) u0))
          (begin
            (map-set payment-history
              { payment-id: payment-id }
              {
                scheme-id: scheme-id,
                total-amount: amount,
                payer: tx-sender,
                execution-counter: counter,
                status: "pending"
              })
            (ok payment-id))
          ERR-SCHEME-INACTIVE))
      (if (is-none scheme-option) ERR-NOT-FOUND ERR-INVALID-AMOUNT))))

;; Distribute payment to all stakeholders in a scheme
(define-public (distribute-payment (payment-id uint))
  (let ((payment-option (map-get? payment-history { payment-id: payment-id })))
    (if (is-some payment-option)
      (let ((payment-info (unwrap! payment-option ERR-NOT-FOUND))
            (scheme-id (get scheme-id payment-info))
            (total-amount (get total-amount payment-info))
            (payer (get payer payment-info)))
        (if (is-eq tx-sender payer)
          (begin
            (map-set payment-history
              { payment-id: payment-id }
              (merge payment-info { status: "distributed" }))
            (ok payment-id))
          ERR-OWNER-ONLY))
      ERR-NOT-FOUND)))

;; Calculate and set distribution for a specific stakeholder
(define-public (set-stakeholder-distribution (payment-id uint) (stakeholder principal))
  (let ((payment-option (map-get? payment-history { payment-id: payment-id })))
    (if (is-some payment-option)
      (let ((payment-info (unwrap! payment-option ERR-NOT-FOUND))
            (scheme-id (get scheme-id payment-info))
            (total-amount (get total-amount payment-info))
            (payer (get payer payment-info))
            (stakeholder-option (map-get? scheme-stakeholders { scheme-id: scheme-id, stakeholder: stakeholder })))
        (if (and (is-eq tx-sender payer) (is-some stakeholder-option))
          (let ((stakeholder-info (unwrap! stakeholder-option ERR-INVALID-STAKEHOLDER))
                (percentage (get percentage stakeholder-info))
                (distribution-amount (calculate-distribution total-amount percentage))
                (counter (increment-global-counter))
                (current-balance (default-to { total-unclaimed: u0 } 
                                   (map-get? stakeholder-balances { stakeholder: stakeholder }))))
            (if (> distribution-amount u0)
              (begin
                (map-set payment-distributions
                  { payment-id: payment-id, stakeholder: stakeholder }
                  { 
                    amount: distribution-amount, 
                    claimed: false,
                    distribution-counter: counter
                  })
                (map-set stakeholder-balances
                  { stakeholder: stakeholder }
                  { total-unclaimed: (+ (get total-unclaimed current-balance) distribution-amount) })
                (ok distribution-amount))
              ERR-ZERO-AMOUNT))
          (if (is-none stakeholder-option) ERR-INVALID-STAKEHOLDER ERR-OWNER-ONLY)))
      ERR-NOT-FOUND)))

;; Claim distributed payment (for stakeholders)
(define-public (claim-payment (payment-id uint))
  (let ((distribution-option (map-get? payment-distributions { payment-id: payment-id, stakeholder: tx-sender })))
    (if (is-some distribution-option)
      (let ((distribution-info (unwrap! distribution-option ERR-NOT-FOUND)))
        (if (not (get claimed distribution-info))
          (let ((amount (get amount distribution-info))
                (current-balance (default-to { total-unclaimed: u0 } 
                                   (map-get? stakeholder-balances { stakeholder: tx-sender }))))
            (begin
              (map-set payment-distributions
                { payment-id: payment-id, stakeholder: tx-sender }
                (merge distribution-info { claimed: true }))
              (map-set stakeholder-balances
                { stakeholder: tx-sender }
                { total-unclaimed: (- (get total-unclaimed current-balance) amount) })
              (ok amount)))
          ERR-ALREADY-CLAIMED))
      ERR-NOT-FOUND)))

;; Toggle payment scheme active status
(define-public (toggle-scheme-status (scheme-id uint))
  (let ((scheme-option (map-get? payment-schemes { scheme-id: scheme-id })))
    (if (and (is-some scheme-option) (is-contract-owner))
      (let ((scheme (unwrap! scheme-option ERR-NOT-FOUND))
            (current-status (get active scheme)))
        (begin
          (map-set payment-schemes
            { scheme-id: scheme-id }
            (merge scheme { active: (not current-status) }))
          (ok (not current-status))))
      (if (is-none scheme-option) ERR-NOT-FOUND ERR-OWNER-ONLY))))

;; Read-only Functions

;; Get payment scheme details
(define-read-only (get-payment-scheme (scheme-id uint))
  (map-get? payment-schemes { scheme-id: scheme-id }))

;; Get stakeholder info for a scheme
(define-read-only (get-stakeholder-info (scheme-id uint) (stakeholder principal))
  (map-get? scheme-stakeholders { scheme-id: scheme-id, stakeholder: stakeholder }))

;; Get payment history
(define-read-only (get-payment-info (payment-id uint))
  (map-get? payment-history { payment-id: payment-id }))

;; Get distribution info
(define-read-only (get-distribution-info (payment-id uint) (stakeholder principal))
  (map-get? payment-distributions { payment-id: payment-id, stakeholder: stakeholder }))

;; Get stakeholder balance
(define-read-only (get-stakeholder-balance (stakeholder principal))
  (default-to { total-unclaimed: u0 } 
    (map-get? stakeholder-balances { stakeholder: stakeholder })))

;; Get current scheme ID nonce
(define-read-only (get-current-scheme-id)
  (var-get scheme-id-nonce))

;; Get current payment ID nonce
(define-read-only (get-current-payment-id)
  (var-get payment-id-nonce))

;; Check if contract is active
(define-read-only (is-contract-active)
  (var-get contract-active))

;; Get global counter value
(define-read-only (get-global-counter)
  (var-get global-counter))

;; Emergency function to deactivate contract
(define-public (emergency-shutdown)
  (if (is-contract-owner)
    (begin
      (var-set contract-active false)
      (ok true))
    ERR-OWNER-ONLY))

;; Reactivate contract (only owner)
(define-public (reactivate-contract)
  (if (is-contract-owner)
    (begin
      (var-set contract-active true)
      (ok true))
    ERR-OWNER-ONLY))