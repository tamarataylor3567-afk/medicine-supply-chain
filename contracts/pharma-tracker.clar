;; Medicine Supply Chain Tracker
;; A comprehensive pharmaceutical tracking system to combat counterfeit drugs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-batch-exists (err u102))
(define-constant err-batch-not-found (err u103))
(define-constant err-manufacturer-not-registered (err u104))
(define-constant err-invalid-transfer (err u105))
(define-constant err-batch-expired (err u106))
(define-constant err-batch-recalled (err u107))
(define-constant err-invalid-status (err u108))
(define-constant err-participant-not-registered (err u109))
(define-constant err-invalid-date (err u110))
(define-constant err-already-registered (err u111))

;; Participant roles
(define-constant role-manufacturer u1)
(define-constant role-distributor u2)
(define-constant role-pharmacy u3)
(define-constant role-hospital u4)
(define-constant role-regulator u5)

;; Batch status codes
(define-constant status-manufactured u1)
(define-constant status-in-transit u2)
(define-constant status-warehoused u3)
(define-constant status-dispensed u4)
(define-constant status-recalled u5)

;; Data Variables
(define-data-var batch-counter uint u0)
(define-data-var participant-counter uint u0)
(define-data-var transfer-counter uint u0)
(define-data-var inspection-counter uint u0)

;; Data Maps

;; Participant registry with verification status
(define-map participants
  principal
  {
    participant-id: uint,
    role: uint,
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    registered-at: uint,
    is-active: bool,
    verification-score: uint
  }
)

;; Medicine batch records
(define-map medicine-batches
  uint
  {
    batch-number: (string-ascii 50),
    manufacturer: principal,
    drug-name: (string-ascii 100),
    drug-composition: (string-ascii 200),
    manufacturing-date: uint,
    expiration-date: uint,
    quantity: uint,
    unit-type: (string-ascii 20),
    current-holder: principal,
    current-status: uint,
    is-recalled: bool,
    recall-reason: (string-ascii 200),
    created-at: uint
  }
)

;; Batch lookup by batch number string
(define-map batch-number-lookup
  (string-ascii 50)
  uint
)

;; Transfer history for chain of custody
(define-map batch-transfers
  uint
  {
    batch-id: uint,
    from-party: principal,
    to-party: principal,
    transfer-date: uint,
    location: (string-ascii 100),
    transport-conditions: (string-ascii 100),
    verified: bool
  }
)

;; Quality inspection records
(define-map quality-inspections
  uint
  {
    batch-id: uint,
    inspector: principal,
    inspection-date: uint,
    temperature-min: int,
    temperature-max: int,
    humidity-level: uint,
    seal-intact: bool,
    quality-passed: bool,
    notes: (string-ascii 200)
  }
)

;; Batch transfer count tracking
(define-map batch-transfer-count
  uint
  uint
)

;; Batch inspection count tracking
(define-map batch-inspection-count
  uint
  uint
)

;; Read-only functions

;; Get participant details
(define-read-only (get-participant (account principal))
  (map-get? participants account)
)

;; Get medicine batch by ID
(define-read-only (get-batch (batch-id uint))
  (map-get? medicine-batches batch-id)
)

;; Get batch by batch number string
(define-read-only (get-batch-by-number (batch-number (string-ascii 50)))
  (let
    (
      (batch-id (map-get? batch-number-lookup batch-number))
    )
    (match batch-id
      id (map-get? medicine-batches id)
      none
    )
  )
)

;; Get transfer record
(define-read-only (get-transfer (transfer-id uint))
  (map-get? batch-transfers transfer-id)
)

;; Get inspection record
(define-read-only (get-inspection (inspection-id uint))
  (map-get? quality-inspections inspection-id)
)

;; Check if batch is valid and safe
(define-read-only (verify-batch-authenticity (batch-id uint))
  (let
    (
      (batch (map-get? medicine-batches batch-id))
      (current-block stacks-block-height)
    )
    (match batch
      batch-data
        (ok {
          is-authentic: true,
          is-recalled: (get is-recalled batch-data),
          is-expired: (> current-block (get expiration-date batch-data)),
          manufacturer: (get manufacturer batch-data),
          current-holder: (get current-holder batch-data),
          status: (get current-status batch-data)
        })
      (err err-batch-not-found)
    )
  )
)

;; Get total transfers for a batch
(define-read-only (get-batch-transfer-count (batch-id uint))
  (default-to u0 (map-get? batch-transfer-count batch-id))
)

;; Get total inspections for a batch
(define-read-only (get-batch-inspection-count (batch-id uint))
  (default-to u0 (map-get? batch-inspection-count batch-id))
)

;; Check if participant is registered
(define-read-only (is-participant-registered (account principal))
  (is-some (map-get? participants account))
)

;; Get current batch counter
(define-read-only (get-batch-counter)
  (var-get batch-counter)
)

;; Get current participant counter
(define-read-only (get-participant-counter)
  (var-get participant-counter)
)

;; Public functions

;; Register a new supply chain participant
(define-public (register-participant (role uint) (name (string-ascii 100)) (license-number (string-ascii 50)))
  (let
    (
      (participant-id (+ (var-get participant-counter) u1))
    )
    (asserts! (is-none (map-get? participants tx-sender)) (err err-already-registered))
    (asserts! (and (>= role u1) (<= role u5)) (err err-invalid-status))
    (map-set participants
      tx-sender
      {
        participant-id: participant-id,
        role: role,
        name: name,
        license-number: license-number,
        registered-at: stacks-block-height,
        is-active: true,
        verification-score: u100
      }
    )
    (var-set participant-counter participant-id)
    (ok participant-id)
  )
)

;; Deactivate a participant (owner only)
(define-public (deactivate-participant (account principal))
  (let
    (
      (participant (unwrap! (map-get? participants account) (err err-participant-not-registered)))
    )
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    (map-set participants
      account
      (merge participant { is-active: false })
    )
    (ok true)
  )
)

;; Create a new medicine batch (manufacturer only)
(define-public (create-batch
  (batch-number (string-ascii 50))
  (drug-name (string-ascii 100))
  (drug-composition (string-ascii 200))
  (manufacturing-date uint)
  (expiration-date uint)
  (quantity uint)
  (unit-type (string-ascii 20))
)
  (let
    (
      (batch-id (+ (var-get batch-counter) u1))
      (participant (unwrap! (map-get? participants tx-sender) (err err-manufacturer-not-registered)))
    )
    (asserts! (is-eq (get role participant) role-manufacturer) (err err-not-authorized))
    (asserts! (get is-active participant) (err err-not-authorized))
    (asserts! (is-none (map-get? batch-number-lookup batch-number)) (err err-batch-exists))
    (asserts! (< manufacturing-date expiration-date) (err err-invalid-date))
    (asserts! (> quantity u0) (err err-invalid-status))
    
    (map-set medicine-batches
      batch-id
      {
        batch-number: batch-number,
        manufacturer: tx-sender,
        drug-name: drug-name,
        drug-composition: drug-composition,
        manufacturing-date: manufacturing-date,
        expiration-date: expiration-date,
        quantity: quantity,
        unit-type: unit-type,
        current-holder: tx-sender,
        current-status: status-manufactured,
        is-recalled: false,
        recall-reason: "",
        created-at: stacks-block-height
      }
    )
    
    (map-set batch-number-lookup batch-number batch-id)
    (map-set batch-transfer-count batch-id u0)
    (map-set batch-inspection-count batch-id u0)
    (var-set batch-counter batch-id)
    (ok batch-id)
  )
)

;; Transfer batch to another participant
(define-public (transfer-batch
  (batch-id uint)
  (to-party principal)
  (location (string-ascii 100))
  (transport-conditions (string-ascii 100))
)
  (let
    (
      (batch (unwrap! (map-get? medicine-batches batch-id) (err err-batch-not-found)))
      (from-participant (unwrap! (map-get? participants tx-sender) (err err-participant-not-registered)))
      (to-participant (unwrap! (map-get? participants to-party) (err err-participant-not-registered)))
      (transfer-id (+ (var-get transfer-counter) u1))
      (current-transfer-count (get-batch-transfer-count batch-id))
    )
    (asserts! (is-eq (get current-holder batch) tx-sender) (err err-invalid-transfer))
    (asserts! (get is-active from-participant) (err err-not-authorized))
    (asserts! (get is-active to-participant) (err err-not-authorized))
    (asserts! (not (get is-recalled batch)) (err err-batch-recalled))
    (asserts! (< stacks-block-height (get expiration-date batch)) (err err-batch-expired))
    
    (map-set batch-transfers
      transfer-id
      {
        batch-id: batch-id,
        from-party: tx-sender,
        to-party: to-party,
        transfer-date: stacks-block-height,
        location: location,
        transport-conditions: transport-conditions,
        verified: false
      }
    )
    
    (map-set medicine-batches
      batch-id
      (merge batch {
        current-holder: to-party,
        current-status: status-in-transit
      })
    )
    
    (map-set batch-transfer-count batch-id (+ current-transfer-count u1))
    (var-set transfer-counter transfer-id)
    (ok transfer-id)
  )
)

;; Confirm receipt and update status
(define-public (confirm-receipt (batch-id uint) (new-status uint))
  (let
    (
      (batch (unwrap! (map-get? medicine-batches batch-id) (err err-batch-not-found)))
      (participant (unwrap! (map-get? participants tx-sender) (err err-participant-not-registered)))
    )
    (asserts! (is-eq (get current-holder batch) tx-sender) (err err-invalid-transfer))
    (asserts! (get is-active participant) (err err-not-authorized))
    (asserts! (and (>= new-status u1) (<= new-status u5)) (err err-invalid-status))
    
    (map-set medicine-batches
      batch-id
      (merge batch { current-status: new-status })
    )
    (ok true)
  )
)

;; Record quality inspection
(define-public (record-inspection
  (batch-id uint)
  (temperature-min int)
  (temperature-max int)
  (humidity-level uint)
  (seal-intact bool)
  (quality-passed bool)
  (notes (string-ascii 200))
)
  (let
    (
      (batch (unwrap! (map-get? medicine-batches batch-id) (err err-batch-not-found)))
      (participant (unwrap! (map-get? participants tx-sender) (err err-participant-not-registered)))
      (inspection-id (+ (var-get inspection-counter) u1))
      (current-inspection-count (get-batch-inspection-count batch-id))
    )
    (asserts! (get is-active participant) (err err-not-authorized))
    (asserts! (or 
      (is-eq (get role participant) role-regulator)
      (is-eq (get current-holder batch) tx-sender)
    ) (err err-not-authorized))
    
    (map-set quality-inspections
      inspection-id
      {
        batch-id: batch-id,
        inspector: tx-sender,
        inspection-date: stacks-block-height,
        temperature-min: temperature-min,
        temperature-max: temperature-max,
        humidity-level: humidity-level,
        seal-intact: seal-intact,
        quality-passed: quality-passed,
        notes: notes
      }
    )
    
    (map-set batch-inspection-count batch-id (+ current-inspection-count u1))
    (var-set inspection-counter inspection-id)
    (ok inspection-id)
  )
)

;; Recall a batch (manufacturer or regulator only)
(define-public (recall-batch (batch-id uint) (reason (string-ascii 200)))
  (let
    (
      (batch (unwrap! (map-get? medicine-batches batch-id) (err err-batch-not-found)))
      (participant (unwrap! (map-get? participants tx-sender) (err err-participant-not-registered)))
    )
    (asserts! (or
      (is-eq (get manufacturer batch) tx-sender)
      (is-eq (get role participant) role-regulator)
    ) (err err-not-authorized))
    (asserts! (get is-active participant) (err err-not-authorized))
    
    (map-set medicine-batches
      batch-id
      (merge batch {
        is-recalled: true,
        recall-reason: reason,
        current-status: status-recalled
      })
    )
    (ok true)
  )
)

;; Update participant verification score (owner only)
(define-public (update-verification-score (account principal) (new-score uint))
  (let
    (
      (participant (unwrap! (map-get? participants account) (err err-participant-not-registered)))
    )
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    (asserts! (<= new-score u100) (err err-invalid-status))
    
    (map-set participants
      account
      (merge participant { verification-score: new-score })
    )
    (ok true)
  )
)

;; Verify transfer record (recipient only)
(define-public (verify-transfer (transfer-id uint))
  (let
    (
      (transfer (unwrap! (map-get? batch-transfers transfer-id) (err err-batch-not-found)))
    )
    (asserts! (is-eq (get to-party transfer) tx-sender) (err err-not-authorized))
    
    (map-set batch-transfers
      transfer-id
      (merge transfer { verified: true })
    )
    (ok true)
  )
)


