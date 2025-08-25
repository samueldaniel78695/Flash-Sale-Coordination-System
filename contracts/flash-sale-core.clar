;; Flash Sale Core Contract
;; Main coordination hub for flash sale management

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-INPUT (err u101))
(define-constant ERR-SALE-NOT-FOUND (err u102))
(define-constant ERR-SALE-NOT-ACTIVE (err u103))
(define-constant ERR-SALE-ALREADY-EXISTS (err u104))
(define-constant ERR-INVALID-TIMESTAMP (err u105))
(define-constant ERR-SALE-ENDED (err u106))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Sale status constants
(define-constant STATUS-PENDING u0)
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-ENDED u2)
(define-constant STATUS-CANCELLED u3)

;; Platform configuration tuple
(define-map platform-configs
  { sale-id: uint, platform: (string-ascii 20) }
  {
    allocation: uint,
    max-per-customer: uint,
    enabled: bool
  }
)

;; Flash sale data structure
(define-map flash-sales
  { sale-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    creator: principal,
    start-time: uint,
    end-time: uint,
    status: uint,
    total-sales: uint,
    total-revenue: uint,
    created-at: uint
  }
)

;; Customer purchase tracking
(define-map customer-purchases
  { sale-id: uint, customer: principal, platform: (string-ascii 20) }
  {
    quantity: uint,
    total-spent: uint,
    last-purchase: uint
  }
)

;; Sale counter for unique IDs
(define-data-var sale-counter uint u0)

;; Authorized operators
(define-map authorized-operators principal bool)

;; Read-only functions

;; Get flash sale details
(define-read-only (get-flash-sale (sale-id uint))
  (map-get? flash-sales { sale-id: sale-id })
)

;; Get platform configuration
(define-read-only (get-platform-config (sale-id uint) (platform (string-ascii 20)))
  (map-get? platform-configs { sale-id: sale-id, platform: platform })
)

;; Get customer purchase history
(define-read-only (get-customer-purchases (sale-id uint) (customer principal) (platform (string-ascii 20)))
  (map-get? customer-purchases { sale-id: sale-id, customer: customer, platform: platform })
)

;; Check if sale is active
(define-read-only (is-sale-active (sale-id uint))
  (match (get-flash-sale sale-id)
    sale-data (and
                (is-eq (get status sale-data) STATUS-ACTIVE)
                (>= block-height (get start-time sale-data))
                (<= block-height (get end-time sale-data)))
    false
  )
)

;; Get current sale counter
(define-read-only (get-sale-counter)
  (var-get sale-counter)
)

;; Check if principal is authorized
(define-read-only (is-authorized (operator principal))
  (or
    (is-eq operator CONTRACT-OWNER)
    (default-to false (map-get? authorized-operators operator))
  )
)

;; Private functions

;; Validate sale timestamps
(define-private (validate-timestamps (start-time uint) (end-time uint))
  (and
    (> start-time block-height)
    (> end-time start-time)
    (< (- end-time start-time) u144000) ;; Max 100 days (assuming 1 block = 10 minutes)
  )
)

;; Update sale status based on current time
(define-private (update-sale-status (sale-id uint))
  (match (get-flash-sale sale-id)
    sale-data
      (let ((current-status (get status sale-data))
            (start-time (get start-time sale-data))
            (end-time (get end-time sale-data)))
        (if (and (is-eq current-status STATUS-PENDING) (>= block-height start-time))
          (map-set flash-sales { sale-id: sale-id }
            (merge sale-data { status: STATUS-ACTIVE }))
          (if (and (is-eq current-status STATUS-ACTIVE) (>= block-height end-time))
            (map-set flash-sales { sale-id: sale-id }
              (merge sale-data { status: STATUS-ENDED }))
            true)))
    false
  )
)

;; Public functions

;; Add authorized operator
(define-public (add-authorized-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set authorized-operators operator true)
    (ok true)
  )
)

;; Remove authorized operator
(define-public (remove-authorized-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-delete authorized-operators operator)
    (ok true)
  )
)

;; Create a new flash sale
(define-public (create-flash-sale
  (name (string-ascii 100))
  (description (string-ascii 500))
  (start-time uint)
  (end-time uint))
  (let ((new-sale-id (+ (var-get sale-counter) u1)))
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (validate-timestamps start-time end-time) ERR-INVALID-TIMESTAMP)
    (asserts! (is-none (get-flash-sale new-sale-id)) ERR-SALE-ALREADY-EXISTS)

    (map-set flash-sales { sale-id: new-sale-id }
      {
        name: name,
        description: description,
        creator: tx-sender,
        start-time: start-time,
        end-time: end-time,
        status: STATUS-PENDING,
        total-sales: u0,
        total-revenue: u0,
        created-at: block-height
      })

    (var-set sale-counter new-sale-id)
    (ok new-sale-id)
  )
)

;; Configure platform settings for a sale
(define-public (configure-platform
  (sale-id uint)
  (platform (string-ascii 20))
  (allocation uint)
  (max-per-customer uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (get-flash-sale sale-id)) ERR-SALE-NOT-FOUND)
    (asserts! (> allocation u0) ERR-INVALID-INPUT)
    (asserts! (> max-per-customer u0) ERR-INVALID-INPUT)
    (asserts! (> (len platform) u0) ERR-INVALID-INPUT)

    (map-set platform-configs
      { sale-id: sale-id, platform: platform }
      {
        allocation: allocation,
        max-per-customer: max-per-customer,
        enabled: true
      })
    (ok true)
  )
)

;; Update sale status manually
(define-public (update-sale-status-manual (sale-id uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (get-flash-sale sale-id)) ERR-SALE-NOT-FOUND)
    (ok (update-sale-status sale-id))
  )
)

;; Cancel a flash sale
(define-public (cancel-flash-sale (sale-id uint))
  (match (get-flash-sale sale-id)
    sale-data
      (begin
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (not (is-eq (get status sale-data) STATUS-ENDED)) ERR-SALE-ENDED)
        (map-set flash-sales { sale-id: sale-id }
          (merge sale-data { status: STATUS-CANCELLED }))
        (ok true))
    ERR-SALE-NOT-FOUND
  )
)

;; Record a purchase (called by other contracts)
(define-public (record-purchase
  (sale-id uint)
  (customer principal)
  (platform (string-ascii 20))
  (quantity uint)
  (amount uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-sale-active sale-id) ERR-SALE-NOT-ACTIVE)
    (asserts! (> quantity u0) ERR-INVALID-INPUT)
    (asserts! (> amount u0) ERR-INVALID-INPUT)

    ;; Update sale totals
    (match (get-flash-sale sale-id)
      sale-data
        (map-set flash-sales { sale-id: sale-id }
          (merge sale-data
            {
              total-sales: (+ (get total-sales sale-data) quantity),
              total-revenue: (+ (get total-revenue sale-data) amount)
            }))
      false)

    ;; Update customer purchase history
    (let ((existing-purchases (default-to
            { quantity: u0, total-spent: u0, last-purchase: u0 }
            (get-customer-purchases sale-id customer platform))))
      (map-set customer-purchases
        { sale-id: sale-id, customer: customer, platform: platform }
        {
          quantity: (+ (get quantity existing-purchases) quantity),
          total-spent: (+ (get total-spent existing-purchases) amount),
          last-purchase: block-height
        }))

    (ok true)
  )
)

;; Enable/disable platform for a sale
(define-public (toggle-platform
  (sale-id uint)
  (platform (string-ascii 20))
  (enabled bool))
  (match (get-platform-config sale-id platform)
    config-data
      (begin
        (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
        (map-set platform-configs
          { sale-id: sale-id, platform: platform }
          (merge config-data { enabled: enabled }))
        (ok true))
    ERR-SALE-NOT-FOUND
  )
)

;; Get sale statistics
(define-read-only (get-sale-stats (sale-id uint))
  (match (get-flash-sale sale-id)
    sale-data
      (ok {
        total-sales: (get total-sales sale-data),
        total-revenue: (get total-revenue sale-data),
        status: (get status sale-data),
        time-remaining: (if (> (get end-time sale-data) block-height)
                         (- (get end-time sale-data) block-height)
                         u0)
      })
    ERR-SALE-NOT-FOUND
  )
)
