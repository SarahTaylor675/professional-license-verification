;; verification-service.clar
;; Professional License Verification Service
;; Provides instant verification, profile management, and stakeholder notifications

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-already-exists (err u203))
(define-constant err-invalid-data (err u204))
(define-constant err-verification-failed (err u205))

;; Verification request status
(define-constant verification-pending u1)
(define-constant verification-approved u2)
(define-constant verification-rejected u3)

;; Data Variables
(define-data-var verification-request-nonce uint u0)
(define-data-var professional-profile-nonce uint u0)
(define-data-var verification-certificate-nonce uint u0)
(define-data-var alert-nonce uint u0)

;; Data Maps

;; Store professional profiles
(define-map professional-profiles
  { profile-id: uint }
  {
    professional: principal,
    full-name: (string-utf8 200),
    primary-license-id: uint,
    education: (string-utf8 500),
    specialties: (string-utf8 300),
    years-of-experience: uint,
    board-certifications: (string-utf8 300),
    website: (optional (string-ascii 200)),
    phone: (optional (string-ascii 20)),
    is-verified: bool,
    created-at: uint,
    updated-at: uint
  }
)

;; Map professional to profile
(define-map professional-to-profile
  { professional: principal }
  { profile-id: uint }
)

;; Store verification requests
(define-map verification-requests
  { request-id: uint }
  {
    requester: principal,
    license-id: uint,
    request-type: (string-ascii 100),
    request-date: uint,
    status: uint,
    verified-by: (optional principal),
    verification-date: (optional uint),
    notes: (optional (string-utf8 500))
  }
)

;; Audit trail for verification requests
(define-map verification-audit-trail
  { audit-id: uint }
  {
    request-id: uint,
    requester: principal,
    license-id: uint,
    timestamp: uint,
    requester-type: (string-ascii 100),
    purpose: (string-utf8 300)
  }
)

;; Store verification certificates
(define-map verification-certificates
  { certificate-id: uint }
  {
    license-id: uint,
    professional: principal,
    issue-date: uint,
    expiration-date: uint,
    certificate-hash: (buff 32),
    is-valid: bool,
    display-url: (string-ascii 200)
  }
)

;; Store status change alerts
(define-map status-alerts
  { alert-id: uint }
  {
    license-id: uint,
    alert-type: (string-ascii 100),
    old-status: uint,
    new-status: uint,
    alert-date: uint,
    message: (string-utf8 300),
    recipients: (list 20 principal)
  }
)

;; Track fraudulent claims
(define-map fraud-reports
  { report-id: uint }
  {
    reported-license-number: (string-ascii 50),
    reported-professional: (optional principal),
    reporter: principal,
    report-date: uint,
    description: (string-utf8 500),
    is-investigated: bool,
    is-confirmed-fraud: bool
  }
)

;; Stakeholder subscriptions for alerts
(define-map alert-subscriptions
  { subscriber: principal }
  { subscribed-license-ids: (list 50 uint) }
)

;; Public Functions

;; Create professional profile
(define-public (create-professional-profile
    (professional principal)
    (full-name (string-utf8 200))
    (primary-license-id uint)
    (education (string-utf8 500))
    (specialties (string-utf8 300))
    (years-of-experience uint)
    (board-certifications (string-utf8 300)))
  (let
    (
      (new-profile-id (+ (var-get professional-profile-nonce) u1))
      (existing-profile (map-get? professional-to-profile { professional: professional }))
    )
    (asserts! (is-none existing-profile) err-already-exists)
    
    (map-set professional-profiles
      { profile-id: new-profile-id }
      {
        professional: professional,
        full-name: full-name,
        primary-license-id: primary-license-id,
        education: education,
        specialties: specialties,
        years-of-experience: years-of-experience,
        board-certifications: board-certifications,
        website: none,
        phone: none,
        is-verified: false,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    
    (map-set professional-to-profile
      { professional: professional }
      { profile-id: new-profile-id }
    )
    
    (var-set professional-profile-nonce new-profile-id)
    (ok new-profile-id)
  )
)

;; Update professional profile
(define-public (update-professional-profile
    (profile-id uint)
    (website (optional (string-ascii 200)))
    (phone (optional (string-ascii 20))))
  (let
    (
      (profile (unwrap! (map-get? professional-profiles { profile-id: profile-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get professional profile)) err-unauthorized)
    
    (map-set professional-profiles
      { profile-id: profile-id }
      (merge profile { website: website, phone: phone, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

;; Verify professional profile
(define-public (verify-profile (profile-id uint))
  (let
    (
      (profile (unwrap! (map-get? professional-profiles { profile-id: profile-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set professional-profiles
      { profile-id: profile-id }
      (merge profile { is-verified: true, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

;; Request license verification
(define-public (request-verification
    (license-id uint)
    (request-type (string-ascii 100))
    (purpose (string-utf8 300)))
  (let
    (
      (new-request-id (+ (var-get verification-request-nonce) u1))
    )
    (map-set verification-requests
      { request-id: new-request-id }
      {
        requester: tx-sender,
        license-id: license-id,
        request-type: request-type,
        request-date: stacks-block-height,
        status: verification-pending,
        verified-by: none,
        verification-date: none,
        notes: none
      }
    )
    
    ;; Record audit trail
    (map-set verification-audit-trail
      { audit-id: new-request-id }
      {
        request-id: new-request-id,
        requester: tx-sender,
        license-id: license-id,
        timestamp: stacks-block-height,
        requester-type: request-type,
        purpose: purpose
      }
    )
    
    (var-set verification-request-nonce new-request-id)
    (ok new-request-id)
  )
)

;; Approve verification request
(define-public (approve-verification
    (request-id uint)
    (notes (optional (string-utf8 500))))
  (let
    (
      (request (unwrap! (map-get? verification-requests { request-id: request-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set verification-requests
      { request-id: request-id }
      (merge request {
        status: verification-approved,
        verified-by: (some tx-sender),
        verification-date: (some stacks-block-height),
        notes: notes
      })
    )
    (ok true)
  )
)

;; Generate verification certificate
(define-public (generate-verification-certificate
    (license-id uint)
    (professional principal)
    (expiration-date uint)
    (certificate-hash (buff 32))
    (display-url (string-ascii 200)))
  (let
    (
      (new-cert-id (+ (var-get verification-certificate-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set verification-certificates
      { certificate-id: new-cert-id }
      {
        license-id: license-id,
        professional: professional,
        issue-date: stacks-block-height,
        expiration-date: expiration-date,
        certificate-hash: certificate-hash,
        is-valid: true,
        display-url: display-url
      }
    )
    
    (var-set verification-certificate-nonce new-cert-id)
    (ok new-cert-id)
  )
)

;; Create status change alert
(define-public (create-status-alert
    (license-id uint)
    (alert-type (string-ascii 100))
    (old-status uint)
    (new-status uint)
    (message (string-utf8 300))
    (recipients (list 20 principal)))
  (let
    (
      (new-alert-id (+ (var-get alert-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set status-alerts
      { alert-id: new-alert-id }
      {
        license-id: license-id,
        alert-type: alert-type,
        old-status: old-status,
        new-status: new-status,
        alert-date: stacks-block-height,
        message: message,
        recipients: recipients
      }
    )
    
    (var-set alert-nonce new-alert-id)
    (ok new-alert-id)
  )
)

;; Report fraudulent credential claim
(define-public (report-fraud
    (reported-license-number (string-ascii 50))
    (reported-professional (optional principal))
    (description (string-utf8 500)))
  (let
    (
      (new-report-id (+ (var-get alert-nonce) u1))
    )
    (map-set fraud-reports
      { report-id: new-report-id }
      {
        reported-license-number: reported-license-number,
        reported-professional: reported-professional,
        reporter: tx-sender,
        report-date: stacks-block-height,
        description: description,
        is-investigated: false,
        is-confirmed-fraud: false
      }
    )
    (ok new-report-id)
  )
)

;; Subscribe to license alerts
(define-public (subscribe-to-alerts (license-id uint))
  (let
    (
      (current-subs (default-to { subscribed-license-ids: (list) } (map-get? alert-subscriptions { subscriber: tx-sender })))
    )
    (map-set alert-subscriptions
      { subscriber: tx-sender }
      { subscribed-license-ids: (unwrap-panic (as-max-len? (append (get subscribed-license-ids current-subs) license-id) u50)) }
    )
    (ok true)
  )
)

;; Read-only functions

;; Get professional profile by ID
(define-read-only (get-professional-profile (profile-id uint))
  (map-get? professional-profiles { profile-id: profile-id })
)

;; Get profile by professional address
(define-read-only (get-profile-by-professional (professional principal))
  (match (map-get? professional-to-profile { professional: professional })
    mapping (map-get? professional-profiles { profile-id: (get profile-id mapping) })
    none
  )
)

;; Get verification request
(define-read-only (get-verification-request (request-id uint))
  (map-get? verification-requests { request-id: request-id })
)

;; Get audit trail entry
(define-read-only (get-audit-trail (audit-id uint))
  (map-get? verification-audit-trail { audit-id: audit-id })
)

;; Get verification certificate
(define-read-only (get-verification-certificate (certificate-id uint))
  (map-get? verification-certificates { certificate-id: certificate-id })
)

;; Get status alert
(define-read-only (get-status-alert (alert-id uint))
  (map-get? status-alerts { alert-id: alert-id })
)

;; Get fraud report
(define-read-only (get-fraud-report (report-id uint))
  (map-get? fraud-reports { report-id: report-id })
)

;; Get alert subscriptions
(define-read-only (get-alert-subscriptions (subscriber principal))
  (map-get? alert-subscriptions { subscriber: subscriber })
)

;; Check if certificate is valid
(define-read-only (is-certificate-valid (certificate-id uint))
  (match (map-get? verification-certificates { certificate-id: certificate-id })
    cert (ok (and (get is-valid cert) (> (get expiration-date cert) stacks-block-height)))
    err-not-found
  )
)

;; Get total verification requests
(define-read-only (get-total-verification-requests)
  (ok (var-get verification-request-nonce))
)

;; Get total certificates issued
(define-read-only (get-total-certificates)
  (ok (var-get verification-certificate-nonce))
)

;; Get total profiles created
(define-read-only (get-total-profiles)
  (ok (var-get professional-profile-nonce))
)

;; title: verification-service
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

