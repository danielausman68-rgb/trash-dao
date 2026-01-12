;; TrashDAO - Decentralized Waste Collection System
;; A comprehensive waste collection contract that incentivizes collectors through verified pickup rewards

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u1001))
(define-constant ERR_INSUFFICIENT_STAKE (err u1002))
(define-constant ERR_SITE_NOT_FOUND (err u1003))
(define-constant ERR_COLLECTOR_NOT_FOUND (err u1004))
(define-constant ERR_PICKUP_NOT_FOUND (err u1005))
(define-constant ERR_ALREADY_VERIFIED (err u1006))
(define-constant ERR_INSUFFICIENT_FUNDS (err u1007))
(define-constant ERR_INVALID_VERIFICATION (err u1008))
(define-constant ERR_SITE_ALREADY_EXISTS (err u1009))
(define-constant ERR_COLLECTOR_ALREADY_EXISTS (err u1010))
(define-constant ERR_MINIMUM_VALIDATORS_NOT_MET (err u1011))
(define-constant ERR_PICKUP_EXPIRED (err u1012))
(define-constant ERR_ALREADY_CLAIMED (err u1013))

;; Minimum stake required to become a collector (in microSTX)
(define-constant MIN_COLLECTOR_STAKE u1000000)
;; Minimum validators required for pickup verification
(define-constant MIN_VALIDATORS_REQUIRED u2)
;; Pickup expiration time in blocks
(define-constant PICKUP_EXPIRATION_BLOCKS u1440)
;; Maximum reward per pickup
(define-constant MAX_PICKUP_REWARD u500000)

;; Data Variables
(define-data-var site-counter uint u0)
(define-data-var pickup-counter uint u0)
(define-data-var total-reward-pool uint u0)
(define-data-var platform-fee-rate uint u50) ;; 0.5% in basis points

;; Collection Site Data Structure
(define-map collection-sites
  uint ;; site-id
  {
    creator: principal,
    location-hash: (string-ascii 64), ;; Hash of GPS coordinates
    description: (string-utf8 256),
    reward-amount: uint,
    priority-level: uint, ;; 1-5, higher is more urgent
    is-active: bool,
    created-at: uint,
    total-pickups: uint,
    last-pickup: uint
  }
)

;; Collector Data Structure
(define-map collectors
  principal ;; collector address
  {
    stake-amount: uint,
    reputation-score: uint, ;; 0-1000
    total-pickups: uint,
    successful-pickups: uint,
    pending-rewards: uint,
    is-active: bool,
    registered-at: uint,
    last-activity: uint
  }
)

;; Pickup Submission Data Structure
(define-map pickup-submissions
  uint ;; pickup-id
  {
    site-id: uint,
    collector: principal,
    evidence-hash: (string-ascii 64), ;; Hash of photo/evidence
    submitted-at: uint,
    verification-count: uint,
    is-verified: bool,
    is-disputed: bool,
    reward-claimed: bool,
    quality-score: uint ;; 0-100
  }
)

;; Verification Data Structure
(define-map pickup-verifications
  { pickup-id: uint, validator: principal }
  {
    verified: bool,
    quality-rating: uint, ;; 1-10
    verified-at: uint,
    comments-hash: (string-ascii 64)
  }
)

;; Validator Authorization
(define-map authorized-validators
  principal
  {
    is-authorized: bool,
    verification-count: uint,
    accuracy-score: uint, ;; 0-1000
    authorized-at: uint
  }
)

;; Public Functions

;; Register a new waste collection site
(define-public (register-collection-site
  (location-hash (string-ascii 64))
  (description (string-utf8 256))
  (reward-amount uint)
  (priority-level uint))
  (let
    (
      (new-site-id (+ (var-get site-counter) u1))
      (current-block stacks-block-height)
    )
    ;; Validate inputs
    (asserts! (<= reward-amount MAX_PICKUP_REWARD) ERR_INSUFFICIENT_FUNDS)
    (asserts! (and (>= priority-level u1) (<= priority-level u5)) ERR_NOT_AUTHORIZED)
    (asserts! (> (len location-hash) u0) ERR_NOT_AUTHORIZED)
    
    ;; Check if site already exists (simplified check)
    (asserts! (is-none (map-get? collection-sites new-site-id)) ERR_SITE_ALREADY_EXISTS)
    
    ;; Create new collection site
    (map-set collection-sites new-site-id
      {
        creator: tx-sender,
        location-hash: location-hash,
        description: description,
        reward-amount: reward-amount,
        priority-level: priority-level,
        is-active: true,
        created-at: current-block,
        total-pickups: u0,
        last-pickup: u0
      }
    )
    
    ;; Update site counter
    (var-set site-counter new-site-id)
    
    (ok new-site-id)
  )
)

;; Register as a waste collector
(define-public (register-collector (stake-amount uint))
  (let
    (
      (current-block stacks-block-height)
    )
    ;; Check minimum stake requirement
    (asserts! (>= stake-amount MIN_COLLECTOR_STAKE) ERR_INSUFFICIENT_STAKE)
    
    ;; Check if collector is already registered
    (asserts! (is-none (map-get? collectors tx-sender)) ERR_COLLECTOR_ALREADY_EXISTS)
    
    ;; Transfer stake to contract (simplified - in real implementation would use STX transfer)
    ;; (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    
    ;; Register collector
    (map-set collectors tx-sender
      {
        stake-amount: stake-amount,
        reputation-score: u500, ;; Start with neutral reputation
        total-pickups: u0,
        successful-pickups: u0,
        pending-rewards: u0,
        is-active: true,
        registered-at: current-block,
        last-activity: current-block
      }
    )
    
    (ok true)
  )
)

;; Submit a pickup for verification
(define-public (submit-pickup
  (site-id uint)
  (evidence-hash (string-ascii 64)))
  (let
    (
      (new-pickup-id (+ (var-get pickup-counter) u1))
      (current-block stacks-block-height)
      (site-data (unwrap! (map-get? collection-sites site-id) ERR_SITE_NOT_FOUND))
      (collector-data (unwrap! (map-get? collectors tx-sender) ERR_COLLECTOR_NOT_FOUND))
    )
    ;; Verify collector is active
    (asserts! (get is-active collector-data) ERR_NOT_AUTHORIZED)
    
    ;; Verify site is active
    (asserts! (get is-active site-data) ERR_SITE_NOT_FOUND)
    
    ;; Verify evidence is provided
    (asserts! (> (len evidence-hash) u0) ERR_NOT_AUTHORIZED)
    
    ;; Create pickup submission
    (map-set pickup-submissions new-pickup-id
      {
        site-id: site-id,
        collector: tx-sender,
        evidence-hash: evidence-hash,
        submitted-at: current-block,
        verification-count: u0,
        is-verified: false,
        is-disputed: false,
        reward-claimed: false,
        quality-score: u0
      }
    )
    
    ;; Update counters
    (var-set pickup-counter new-pickup-id)
    
    ;; Update collector activity
    (map-set collectors tx-sender
      (merge collector-data
        {
          total-pickups: (+ (get total-pickups collector-data) u1),
          last-activity: current-block
        }
      )
    )
    
    (ok new-pickup-id)
  )
)

;; Verify a pickup submission (validators only)
(define-public (verify-pickup
  (pickup-id uint)
  (quality-rating uint)
  (verified bool)
  (comments-hash (string-ascii 64)))
  (let
    (
      (pickup-data (unwrap! (map-get? pickup-submissions pickup-id) ERR_PICKUP_NOT_FOUND))
      (validator-data (unwrap! (map-get? authorized-validators tx-sender) ERR_NOT_AUTHORIZED))
      (current-block stacks-block-height)
      (verification-key { pickup-id: pickup-id, validator: tx-sender })
    )
    ;; Check if validator is authorized
    (asserts! (get is-authorized validator-data) ERR_NOT_AUTHORIZED)
    
    ;; Check if pickup is not already verified
    (asserts! (not (get is-verified pickup-data)) ERR_ALREADY_VERIFIED)
    
    ;; Check if pickup has not expired
    (asserts! (< (- current-block (get submitted-at pickup-data)) PICKUP_EXPIRATION_BLOCKS) ERR_PICKUP_EXPIRED)
    
    ;; Check if validator hasn't already verified this pickup
    (asserts! (is-none (map-get? pickup-verifications verification-key)) ERR_ALREADY_VERIFIED)
    
    ;; Validate quality rating
    (asserts! (and (>= quality-rating u1) (<= quality-rating u10)) ERR_INVALID_VERIFICATION)
    
    ;; Record verification
    (map-set pickup-verifications verification-key
      {
        verified: verified,
        quality-rating: quality-rating,
        verified-at: current-block,
        comments-hash: comments-hash
      }
    )
    
    ;; Update pickup verification count
    (let
      (
        (new-verification-count (+ (get verification-count pickup-data) u1))
      )
      (map-set pickup-submissions pickup-id
        (merge pickup-data
          {
            verification-count: new-verification-count,
            is-verified: (>= new-verification-count MIN_VALIDATORS_REQUIRED),
            quality-score: (if verified quality-rating u0)
          }
        )
      )
      
      ;; Update validator stats
      (map-set authorized-validators tx-sender
        (merge validator-data
          {
            verification-count: (+ (get verification-count validator-data) u1)
          }
        )
      )
      
      (ok true)
    )
  )
)

;; Claim rewards for verified pickups
(define-public (claim-rewards (pickup-id uint))
  (let
    (
      (pickup-data (unwrap! (map-get? pickup-submissions pickup-id) ERR_PICKUP_NOT_FOUND))
      (site-data (unwrap! (map-get? collection-sites (get site-id pickup-data)) ERR_SITE_NOT_FOUND))
      (collector-data (unwrap! (map-get? collectors (get collector pickup-data)) ERR_COLLECTOR_NOT_FOUND))
      (reward-amount (get reward-amount site-data))
    )
    ;; Check if pickup is verified
    (asserts! (get is-verified pickup-data) ERR_NOT_AUTHORIZED)
    
    ;; Check if reward not already claimed
    (asserts! (not (get reward-claimed pickup-data)) ERR_ALREADY_CLAIMED)
    
    ;; Check if caller is the collector
    (asserts! (is-eq tx-sender (get collector pickup-data)) ERR_NOT_AUTHORIZED)
    
    ;; Check if contract has sufficient funds
    (asserts! (>= (var-get total-reward-pool) reward-amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Mark reward as claimed
    (map-set pickup-submissions pickup-id
      (merge pickup-data { reward-claimed: true })
    )
    
    ;; Update collector successful pickups
    (map-set collectors (get collector pickup-data)
      (merge collector-data
        {
          successful-pickups: (+ (get successful-pickups collector-data) u1),
          pending-rewards: (+ (get pending-rewards collector-data) reward-amount)
        }
      )
    )
    
    ;; Update site stats
    (map-set collection-sites (get site-id pickup-data)
      (merge site-data
        {
          total-pickups: (+ (get total-pickups site-data) u1),
          last-pickup: stacks-block-height
        }
      )
    )
    
    ;; Deduct from reward pool
    (var-set total-reward-pool (- (var-get total-reward-pool) reward-amount))
    
    ;; Transfer rewards (simplified - in real implementation would use STX transfer)
    ;; (try! (as-contract (stx-transfer? reward-amount tx-sender (get collector pickup-data))))
    
    (ok reward-amount)
  )
)

;; Authorize a validator (contract owner only)
(define-public (authorize-validator (validator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    (map-set authorized-validators validator
      {
        is-authorized: true,
        verification-count: u0,
        accuracy-score: u1000, ;; Start with perfect score
        authorized-at: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Fund the reward pool (anyone can contribute)
(define-public (fund-reward-pool (amount uint))
  (begin
    ;; Transfer STX to contract (simplified)
    ;; (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update reward pool
    (var-set total-reward-pool (+ (var-get total-reward-pool) amount))
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get collection site information
(define-read-only (get-collection-site (site-id uint))
  (map-get? collection-sites site-id)
)

;; Get collector information
(define-read-only (get-collector-info (collector principal))
  (map-get? collectors collector)
)

;; Get pickup submission details
(define-read-only (get-pickup-details (pickup-id uint))
  (map-get? pickup-submissions pickup-id)
)

;; Get pickup verification by validator
(define-read-only (get-pickup-verification (pickup-id uint) (validator principal))
  (map-get? pickup-verifications { pickup-id: pickup-id, validator: validator })
)

;; Check if validator is authorized
(define-read-only (is-authorized-validator (validator principal))
  (match (map-get? authorized-validators validator)
    validator-data (get is-authorized validator-data)
    false
  )
)

;; Get current reward pool balance
(define-read-only (get-reward-pool-balance)
  (var-get total-reward-pool)
)

;; Get total number of sites
(define-read-only (get-total-sites)
  (var-get site-counter)
)

;; Get total number of pickups
(define-read-only (get-total-pickups)
  (var-get pickup-counter)
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-sites: (var-get site-counter),
    total-pickups: (var-get pickup-counter),
    reward-pool-balance: (var-get total-reward-pool),
    platform-fee-rate: (var-get platform-fee-rate)
  }
)

;; Private Functions

;; Calculate reputation score based on successful pickups
(define-private (calculate-reputation-score (successful-pickups uint) (total-pickups uint))
  (if (is-eq total-pickups u0)
    u500 ;; Default neutral score
    (/ (* successful-pickups u1000) total-pickups)
  )
)
