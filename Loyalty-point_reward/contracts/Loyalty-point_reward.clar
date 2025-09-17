;; Tokenized Loyalty Points System Smart Contract
;; A comprehensive loyalty program where points are tokenized and transferable

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INSUFFICIENT_BALANCE (err u101))
(define-constant ERR_INVALID_AMOUNT (err u102))
(define-constant ERR_MERCHANT_NOT_FOUND (err u103))
(define-constant ERR_POINTS_EXPIRED (err u104))
(define-constant ERR_INVALID_RECIPIENT (err u105))
(define-constant ERR_MERCHANT_EXISTS (err u106))
(define-constant ERR_REDEMPTION_FAILED (err u107))

;; Data Variables
(define-data-var total-supply uint u0)
(define-data-var contract-paused bool false)
(define-data-var points-expiry-duration uint u31536000) ;; 1 year in seconds (365 * 24 * 60 * 60)

;; Data Maps
(define-map balances principal uint)
(define-map point-history 
  { user: principal, timestamp: uint } 
  { amount: uint, action: (string-ascii 20), merchant: (optional principal) })

(define-map merchants 
  principal 
  { 
    name: (string-ascii 50),
    active: bool,
    points-multiplier: uint,
    total-points-issued: uint,
    registration-time: uint
  })

(define-map user-profiles
  principal
  {
    total-earned: uint,
    total-redeemed: uint,
    last-activity: uint,
    tier: (string-ascii 10)
  })

(define-map point-batches
  { user: principal, batch-id: uint }
  {
    amount: uint,
    issued-at: uint,
    expires-at: uint,
    merchant: principal,
    redeemed: uint
  })

(define-map user-batch-counter principal uint)

;; Authorization Maps
(define-map authorized-merchants principal bool)
(define-map admin-permissions principal bool)

;; Read-only functions

;; Get balance of a user
(define-read-only (get-balance (user principal))
  (default-to u0 (map-get? balances user)))

;; Get total supply
(define-read-only (get-total-supply)
  (var-get total-supply))

;; Check if contract is paused
(define-read-only (is-paused)
  (var-get contract-paused))

;; Get merchant info
(define-read-only (get-merchant-info (merchant principal))
  (map-get? merchants merchant))

;; Get user profile
(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles user))

;; Check if merchant is authorized
(define-read-only (is-authorized-merchant (merchant principal))
  (default-to false (map-get? authorized-merchants merchant)))

;; Get user's point batch info
(define-read-only (get-point-batch (user principal) (batch-id uint))
  (map-get? point-batches { user: user, batch-id: batch-id }))

;; Get user's current batch counter
(define-read-only (get-user-batch-counter (user principal))
  (default-to u0 (map-get? user-batch-counter user)))

;; Calculate available (non-expired) points for a user
(define-read-only (get-available-points (user principal))
  (let ((current-time (get-time)))
    (calculate-available-points user current-time)))

;; Helper function to calculate available points
(define-private (calculate-available-points (user principal) (current-time uint))
  (let ((total-batches (get-user-batch-counter user)))
    (get available (fold calculate-batch-value 
                         (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19 u20)
                         { user: user, current-time: current-time, available: u0, max-batches: total-batches }))))

;; Fold helper for calculating batch values
(define-private (calculate-batch-value 
  (batch-id uint) 
  (state { user: principal, current-time: uint, available: uint, max-batches: uint }))
  (if (> batch-id (get max-batches state))
    state
    (let ((batch (get-point-batch (get user state) batch-id)))
      (match batch
        batch-data
        (if (and (> (get expires-at batch-data) (get current-time state))
                 (> (get amount batch-data) (get redeemed batch-data)))
          (merge state { available: (+ (get available state) 
                                      (- (get amount batch-data) (get redeemed batch-data))) })
          state)
        state))))

;; Get timestamp (using stacks-block-height as time proxy)
(define-private (get-time)
  (+ u1640995200 (* stacks-block-height u600)))

;; Administrative functions

;; Initialize or update admin permissions
(define-public (set-admin (admin principal) (granted bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set admin-permissions admin granted)
    (ok true)))

;; Pause/unpause contract
(define-public (toggle-pause)
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) 
                  (default-to false (map-get? admin-permissions tx-sender))) ERR_UNAUTHORIZED)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))))

;; Merchant Management

;; Register a new merchant
(define-public (register-merchant 
  (merchant principal) 
  (name (string-ascii 50)) 
  (multiplier uint))
  (let ((current-time (get-time)))
    (begin
      (asserts! (or (is-eq tx-sender CONTRACT_OWNER) 
                    (default-to false (map-get? admin-permissions tx-sender))) ERR_UNAUTHORIZED)
      (asserts! (is-none (map-get? merchants merchant)) ERR_MERCHANT_EXISTS)
      (asserts! (> multiplier u0) ERR_INVALID_AMOUNT)
      (map-set merchants merchant {
        name: name,
        active: true,
        points-multiplier: multiplier,
        total-points-issued: u0,
        registration-time: current-time
      })
      (map-set authorized-merchants merchant true)
      (ok true))))

;; Update merchant status
(define-public (update-merchant-status (merchant principal) (active bool))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) 
                  (default-to false (map-get? admin-permissions tx-sender))) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? merchants merchant)) ERR_MERCHANT_NOT_FOUND)
    (map-set authorized-merchants merchant active)
    (let ((merchant-data (unwrap! (map-get? merchants merchant) ERR_MERCHANT_NOT_FOUND)))
      (map-set merchants merchant (merge merchant-data { active: active }))
      (ok true))))

;; Core Loyalty Functions

;; Issue points to a user (callable by authorized merchants)
(define-public (issue-points (recipient principal) (amount uint))
  (let (
    (current-time (get-time))
    (expiry-time (+ current-time (var-get points-expiry-duration)))
    (merchant-data (unwrap! (map-get? merchants tx-sender) ERR_UNAUTHORIZED))
    (final-amount (* amount (get points-multiplier merchant-data)))
    (batch-counter (+ (get-user-batch-counter recipient) u1))
  )
    (begin
      (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
      (asserts! (is-authorized-merchant tx-sender) ERR_UNAUTHORIZED)
      (asserts! (> amount u0) ERR_INVALID_AMOUNT)
      (asserts! (get active merchant-data) ERR_UNAUTHORIZED)
      
      ;; Update balances
      (map-set balances recipient (+ (get-balance recipient) final-amount))
      (var-set total-supply (+ (var-get total-supply) final-amount))
      
      ;; Create point batch for expiry tracking
      (map-set point-batches 
        { user: recipient, batch-id: batch-counter }
        {
          amount: final-amount,
          issued-at: current-time,
          expires-at: expiry-time,
          merchant: tx-sender,
          redeemed: u0
        })
      
      ;; Update batch counter
      (map-set user-batch-counter recipient batch-counter)
      
      ;; Update merchant stats
      (map-set merchants tx-sender 
        (merge merchant-data { total-points-issued: (+ (get total-points-issued merchant-data) final-amount) }))
      
      ;; Update user profile
      (let ((profile (default-to 
        { total-earned: u0, total-redeemed: u0, last-activity: u0, tier: "bronze" }
        (map-get? user-profiles recipient))))
        (map-set user-profiles recipient 
          (merge profile { 
            total-earned: (+ (get total-earned profile) final-amount),
            last-activity: current-time,
            tier: (update-user-tier (+ (get total-earned profile) final-amount))
          })))
      
      ;; Log transaction
      (map-set point-history 
        { user: recipient, timestamp: current-time }
        { amount: final-amount, action: "issued", merchant: (some tx-sender) })
      
      (ok final-amount))))

;; Transfer points between users
(define-public (transfer-points (recipient principal) (amount uint))
  (let ((current-time (get-time)))
    (begin
      (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
      (asserts! (not (is-eq tx-sender recipient)) ERR_INVALID_RECIPIENT)
      (asserts! (> amount u0) ERR_INVALID_AMOUNT)
      (asserts! (>= (get-available-points tx-sender) amount) ERR_INSUFFICIENT_BALANCE)
      
      ;; Redeem from sender's oldest batches first (FIFO)
      (try! (redeem-from-batches tx-sender amount))
      
      ;; Add to recipient (as a new batch that doesn't expire)
      (let ((batch-counter (+ (get-user-batch-counter recipient) u1)))
        (map-set point-batches
          { user: recipient, batch-id: batch-counter }
          {
            amount: amount,
            issued-at: current-time,
            expires-at: (+ current-time u315360000), ;; 10 years (transferred points last longer)
            merchant: tx-sender, ;; Track who transferred
            redeemed: u0
          })
        (map-set user-batch-counter recipient batch-counter))
      
      ;; Update balances
      (map-set balances tx-sender (- (get-balance tx-sender) amount))
      (map-set balances recipient (+ (get-balance recipient) amount))
      
      ;; Update user profiles
      (update-user-activity tx-sender current-time)
      (update-user-activity recipient current-time)
      
      ;; Log transactions
      (map-set point-history 
        { user: tx-sender, timestamp: current-time }
        { amount: amount, action: "sent", merchant: none })
      (map-set point-history 
        { user: recipient, timestamp: current-time }
        { amount: amount, action: "received", merchant: none })
      
      (ok true))))

;; Redeem points (burn them)
(define-public (redeem-points (amount uint) (description (string-ascii 50)))
  (let ((current-time (get-time)))
    (begin
      (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
      (asserts! (> amount u0) ERR_INVALID_AMOUNT)
      (asserts! (>= (get-available-points tx-sender) amount) ERR_INSUFFICIENT_BALANCE)
      
      ;; Redeem from oldest batches first
      (try! (redeem-from-batches tx-sender amount))
      
      ;; Update balance and total supply
      (map-set balances tx-sender (- (get-balance tx-sender) amount))
      (var-set total-supply (- (var-get total-supply) amount))
      
      ;; Update user profile
      (let ((profile (default-to 
        { total-earned: u0, total-redeemed: u0, last-activity: u0, tier: "bronze" }
        (map-get? user-profiles tx-sender))))
        (map-set user-profiles tx-sender 
          (merge profile { 
            total-redeemed: (+ (get total-redeemed profile) amount),
            last-activity: current-time
          })))
      
      ;; Log transaction
      (map-set point-history 
        { user: tx-sender, timestamp: current-time }
        { amount: amount, action: "redeemed", merchant: none })
      
      (ok true))))

;; Helper Functions

;; Redeem points from user's batches (FIFO - oldest first)
(define-private (redeem-from-batches (user principal) (amount uint))
  (let ((current-time (get-time)))
    (let ((result (fold redeem-from-batch
                        (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19 u20)
                        { user: user, remaining: amount, current-time: current-time })))
      (if (is-eq (get remaining result) u0)
          (ok true)
          ERR_INSUFFICIENT_BALANCE))))

;; Helper for batch redemption
(define-private (redeem-from-batch 
  (batch-id uint) 
  (state { user: principal, remaining: uint, current-time: uint }))
  (if (is-eq (get remaining state) u0)
    state
    (let ((batch (get-point-batch (get user state) batch-id)))
      (match batch
        batch-data
        (if (and (> (get expires-at batch-data) (get current-time state))
                 (> (get amount batch-data) (get redeemed batch-data)))
          (let ((available (- (get amount batch-data) (get redeemed batch-data)))
                (to-redeem (if (>= available (get remaining state)) 
                             (get remaining state) 
                             available)))
            (map-set point-batches
              { user: (get user state), batch-id: batch-id }
              (merge batch-data { redeemed: (+ (get redeemed batch-data) to-redeem) }))
            (merge state { remaining: (- (get remaining state) to-redeem) }))
          state)
        state))))

;; Update user activity timestamp
(define-private (update-user-activity (user principal) (timestamp uint))
  (let ((profile (default-to 
    { total-earned: u0, total-redeemed: u0, last-activity: u0, tier: "bronze" }
    (map-get? user-profiles user))))
    (map-set user-profiles user 
      (merge profile { last-activity: timestamp }))))

;; Determine user tier based on total earned points
(define-private (update-user-tier (total-earned uint))
  (if (>= total-earned u10000)
    "platinum"
    (if (>= total-earned u5000)
      "gold"
      (if (>= total-earned u1000)
        "silver"
        "bronze"))))

;; Clean up expired points (can be called by anyone)
(define-public (cleanup-expired-points (user principal))
  (let ((current-time (get-time)))
    (let ((result (fold cleanup-batch
                        (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19 u20)
                        { user: user, current-time: current-time, expired-amount: u0 })))
      (ok (get expired-amount result)))))

;; Helper for cleaning up expired batches
(define-private (cleanup-batch 
  (batch-id uint)
  (state { user: principal, current-time: uint, expired-amount: uint }))
  (let ((batch (get-point-batch (get user state) batch-id)))
    (match batch
      batch-data
      (if (and (<= (get expires-at batch-data) (get current-time state))
               (> (get amount batch-data) (get redeemed batch-data)))
        (let ((expired (- (get amount batch-data) (get redeemed batch-data))))
          ;; Mark batch as fully redeemed (expired)
          (map-set point-batches
            { user: (get user state), batch-id: batch-id }
            (merge batch-data { redeemed: (get amount batch-data) }))
          ;; Update balance and total supply
          (map-set balances (get user state) (- (get-balance (get user state)) expired))
          (var-set total-supply (- (var-get total-supply) expired))
          (merge state { expired-amount: (+ (get expired-amount state) expired) }))
        state)
      state)))

;; Emergency functions (only contract owner)

;; Emergency withdrawal (only owner)
(define-public (emergency-pause-and-withdraw)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set contract-paused true)
    (ok true)))

;; Update points expiry duration (only owner)
(define-public (update-expiry-duration (new-duration uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> new-duration u0) ERR_INVALID_AMOUNT)
    (var-set points-expiry-duration new-duration)
    (ok true)))