;; license-ledger.clar
;; Professional License Management System
;; Aggregates and manages professional license data from regulatory agencies

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-data (err u105))

;; License status codes
(define-constant status-active u1)
(define-constant status-suspended u2)
(define-constant status-revoked u3)
(define-constant status-expired u4)
(define-constant status-pending u5)

;; Data Variables
(define-data-var license-nonce uint u0)
(define-data-var disciplinary-action-nonce uint u0)
(define-data-var continuing-education-nonce uint u0)

;; Data Maps

;; Store complete license information
(define-map licenses
  { license-id: uint }
  {
    professional: principal,
    license-number: (string-ascii 50),
    license-type: (string-ascii 100),
    state-jurisdiction: (string-ascii 50),
    issue-date: uint,
    expiration-date: uint,
    status: uint,
    issuing-authority: (string-ascii 200),
    created-at: uint,
    updated-at: uint
  }
)

;; Map professional to their licenses
(define-map professional-licenses
  { professional: principal }
  { license-ids: (list 50 uint) }
)

;; Store disciplinary actions
(define-map disciplinary-actions
  { action-id: uint }
  {
    license-id: uint,
    action-type: (string-ascii 100),
    description: (string-utf8 500),
    action-date: uint,
    resolution-date: (optional uint),
    severity: uint,
    recorded-by: principal,
    is-resolved: bool
  }
)

;; Store continuing education credits
(define-map continuing-education
  { ce-id: uint }
  {
    license-id: uint,
    course-name: (string-utf8 200),
    credits-earned: uint,
    completion-date: uint,
    provider: (string-ascii 200),
    certificate-number: (string-ascii 100),
    verified: bool
  }
)

;; Store insurance information
(define-map insurance-records
  { license-id: uint }
  {
    policy-number: (string-ascii 100),
    provider: (string-ascii 200),
    coverage-amount: uint,
    effective-date: uint,
    expiration-date: uint,
    policy-type: (string-ascii 100),
    is-active: bool
  }
)

;; Store license renewal reminders
(define-map renewal-requirements
  { license-id: uint }
  {
    required-ce-credits: uint,
    earned-ce-credits: uint,
    renewal-deadline: uint,
    renewal-fee: uint,
    reminder-sent: bool
  }
)

;; Public Functions

;; Create new license
(define-public (create-license
    (professional principal)
    (license-number (string-ascii 50))
    (license-type (string-ascii 100))
    (state-jurisdiction (string-ascii 50))
    (issue-date uint)
    (expiration-date uint)
    (issuing-authority (string-ascii 200)))
  (let
    (
      (new-license-id (+ (var-get license-nonce) u1))
      (current-licenses (default-to { license-ids: (list) } (map-get? professional-licenses { professional: professional })))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> expiration-date issue-date) err-invalid-data)
    
    (map-set licenses
      { license-id: new-license-id }
      {
        professional: professional,
        license-number: license-number,
        license-type: license-type,
        state-jurisdiction: state-jurisdiction,
        issue-date: issue-date,
        expiration-date: expiration-date,
        status: status-active,
        issuing-authority: issuing-authority,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    
    (map-set professional-licenses
      { professional: professional }
      { license-ids: (unwrap-panic (as-max-len? (append (get license-ids current-licenses) new-license-id) u50)) }
    )
    
    (var-set license-nonce new-license-id)
    (ok new-license-id)
  )
)

;; Update license status
(define-public (update-license-status (license-id uint) (new-status uint))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (or (is-eq new-status status-active)
                  (is-eq new-status status-suspended)
                  (is-eq new-status status-revoked)
                  (is-eq new-status status-expired)
                  (is-eq new-status status-pending)) err-invalid-status)
    
    (map-set licenses
      { license-id: license-id }
      (merge license { status: new-status, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

;; Record disciplinary action
(define-public (record-disciplinary-action
    (license-id uint)
    (action-type (string-ascii 100))
    (description (string-utf8 500))
    (action-date uint)
    (severity uint))
  (let
    (
      (new-action-id (+ (var-get disciplinary-action-nonce) u1))
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set disciplinary-actions
      { action-id: new-action-id }
      {
        license-id: license-id,
        action-type: action-type,
        description: description,
        action-date: action-date,
        resolution-date: none,
        severity: severity,
        recorded-by: tx-sender,
        is-resolved: false
      }
    )
    
    (var-set disciplinary-action-nonce new-action-id)
    (ok new-action-id)
  )
)

;; Resolve disciplinary action
(define-public (resolve-disciplinary-action (action-id uint) (resolution-date uint))
  (let
    (
      (action (unwrap! (map-get? disciplinary-actions { action-id: action-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set disciplinary-actions
      { action-id: action-id }
      (merge action { resolution-date: (some resolution-date), is-resolved: true })
    )
    (ok true)
  )
)

;; Add continuing education credit
(define-public (add-continuing-education
    (license-id uint)
    (course-name (string-utf8 200))
    (credits-earned uint)
    (completion-date uint)
    (provider (string-ascii 200))
    (certificate-number (string-ascii 100)))
  (let
    (
      (new-ce-id (+ (var-get continuing-education-nonce) u1))
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
      (renewal-req (unwrap! (map-get? renewal-requirements { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set continuing-education
      { ce-id: new-ce-id }
      {
        license-id: license-id,
        course-name: course-name,
        credits-earned: credits-earned,
        completion-date: completion-date,
        provider: provider,
        certificate-number: certificate-number,
        verified: true
      }
    )
    
    ;; Update earned credits
    (map-set renewal-requirements
      { license-id: license-id }
      (merge renewal-req { earned-ce-credits: (+ (get earned-ce-credits renewal-req) credits-earned) })
    )
    
    (var-set continuing-education-nonce new-ce-id)
    (ok new-ce-id)
  )
)

;; Set insurance information
(define-public (set-insurance-record
    (license-id uint)
    (policy-number (string-ascii 100))
    (provider (string-ascii 200))
    (coverage-amount uint)
    (effective-date uint)
    (expiration-date uint)
    (policy-type (string-ascii 100)))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> expiration-date effective-date) err-invalid-data)
    
    (map-set insurance-records
      { license-id: license-id }
      {
        policy-number: policy-number,
        provider: provider,
        coverage-amount: coverage-amount,
        effective-date: effective-date,
        expiration-date: expiration-date,
        policy-type: policy-type,
        is-active: true
      }
    )
    (ok true)
  )
)

;; Set renewal requirements
(define-public (set-renewal-requirements
    (license-id uint)
    (required-ce-credits uint)
    (renewal-deadline uint)
    (renewal-fee uint))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set renewal-requirements
      { license-id: license-id }
      {
        required-ce-credits: required-ce-credits,
        earned-ce-credits: u0,
        renewal-deadline: renewal-deadline,
        renewal-fee: renewal-fee,
        reminder-sent: false
      }
    )
    (ok true)
  )
)

;; Read-only functions

;; Get license details
(define-read-only (get-license (license-id uint))
  (map-get? licenses { license-id: license-id })
)

;; Get professional's licenses
(define-read-only (get-professional-licenses (professional principal))
  (map-get? professional-licenses { professional: professional })
)

;; Get disciplinary action
(define-read-only (get-disciplinary-action (action-id uint))
  (map-get? disciplinary-actions { action-id: action-id })
)

;; Get continuing education record
(define-read-only (get-continuing-education (ce-id uint))
  (map-get? continuing-education { ce-id: ce-id })
)

;; Get insurance record
(define-read-only (get-insurance-record (license-id uint))
  (map-get? insurance-records { license-id: license-id })
)

;; Get renewal requirements
(define-read-only (get-renewal-requirements (license-id uint))
  (map-get? renewal-requirements { license-id: license-id })
)

;; Check if license is active
(define-read-only (is-license-active (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    license (ok (is-eq (get status license) status-active))
    err-not-found
  )
)

;; Get total licenses created
(define-read-only (get-total-licenses)
  (ok (var-get license-nonce))
)

;; Get total disciplinary actions
(define-read-only (get-total-disciplinary-actions)
  (ok (var-get disciplinary-action-nonce))
)

;; title: license-ledger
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

