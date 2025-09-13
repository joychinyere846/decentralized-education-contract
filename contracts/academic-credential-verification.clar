;; Academic Credential Verification Smart Contract
;; This contract handles the issuance and verification of academic credentials

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_ALREADY_EXISTS (err u101))
(define-constant ERR_NOT_FOUND (err u102))
(define-constant ERR_INVALID_PARAMS (err u103))
(define-constant ERR_INSTITUTION_NOT_VERIFIED (err u104))
(define-constant ERR_CREDENTIAL_REVOKED (err u105))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Data structures
(define-map verified-institutions principal bool)
(define-map institution-details 
  principal 
  {
    name: (string-ascii 128),
    country: (string-ascii 64),
    verification-date: uint,
    is-active: bool
  }
)

(define-map credentials
  uint
  {
    credential-id: uint,
    student-principal: principal,
    institution-principal: principal,
    credential-type: (string-ascii 64),
    field-of-study: (string-ascii 128),
    degree-level: (string-ascii 32),
    issue-date: uint,
    graduation-date: uint,
    gpa: (optional uint),
    honors: (optional (string-ascii 64)),
    is-revoked: bool,
    metadata-hash: (buff 32)
  }
)

(define-map student-credentials principal (list 50 uint))
(define-map institution-credentials principal (list 1000 uint))

;; Variables
(define-data-var next-credential-id uint u1)
(define-data-var total-credentials uint u0)
(define-data-var total-institutions uint u0)

;; Private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (is-verified-institution (institution principal))
  (default-to false (map-get? verified-institutions institution))
)

(define-private (increment-credential-id)
  (let ((current-id (var-get next-credential-id)))
    (var-set next-credential-id (+ current-id u1))
    current-id
  )
)

;; Public functions - Institution Management
(define-public (register-institution 
  (institution principal)
  (name (string-ascii 128))
  (country (string-ascii 64))
)
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (not (is-verified-institution institution)) ERR_ALREADY_EXISTS)
    (asserts! (> (len name) u0) ERR_INVALID_PARAMS)
    (asserts! (> (len country) u0) ERR_INVALID_PARAMS)
    
    (map-set verified-institutions institution true)
    (map-set institution-details institution {
      name: name,
      country: country,
      verification-date: block-height,
      is-active: true
    })
    (var-set total-institutions (+ (var-get total-institutions) u1))
    (ok true)
  )
)

(define-public (deactivate-institution (institution principal))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (is-verified-institution institution) ERR_NOT_FOUND)
    
    (map-set verified-institutions institution false)
    (match (map-get? institution-details institution)
      details (begin
               (map-set institution-details institution (merge details { is-active: false }))
               (ok true))
      ERR_NOT_FOUND
    )
  )
)

;; Public functions - Credential Issuance
(define-public (issue-credential
  (student-principal principal)
  (credential-type (string-ascii 64))
  (field-of-study (string-ascii 128))
  (degree-level (string-ascii 32))
  (graduation-date uint)
  (gpa (optional uint))
  (honors (optional (string-ascii 64)))
  (metadata-hash (buff 32))
)
  (let ((credential-id (increment-credential-id))
        (current-student-list (default-to (list) (map-get? student-credentials student-principal)))
        (current-institution-list (default-to (list) (map-get? institution-credentials tx-sender))))
    (begin
      (asserts! (is-verified-institution tx-sender) ERR_INSTITUTION_NOT_VERIFIED)
      (asserts! (> (len credential-type) u0) ERR_INVALID_PARAMS)
      (asserts! (> (len field-of-study) u0) ERR_INVALID_PARAMS)
      (asserts! (> (len degree-level) u0) ERR_INVALID_PARAMS)
      (asserts! (> graduation-date u0) ERR_INVALID_PARAMS)
      
      ;; Store credential
      (map-set credentials credential-id {
        credential-id: credential-id,
        student-principal: student-principal,
        institution-principal: tx-sender,
        credential-type: credential-type,
        field-of-study: field-of-study,
        degree-level: degree-level,
        issue-date: block-height,
        graduation-date: graduation-date,
        gpa: gpa,
        honors: honors,
        is-revoked: false,
        metadata-hash: metadata-hash
      })
      
      ;; Update student credentials list
      (map-set student-credentials student-principal 
        (unwrap! (as-max-len? (append current-student-list credential-id) u50) ERR_INVALID_PARAMS))
      
      ;; Update institution credentials list  
      (map-set institution-credentials tx-sender
        (unwrap! (as-max-len? (append current-institution-list credential-id) u1000) ERR_INVALID_PARAMS))
      
      (var-set total-credentials (+ (var-get total-credentials) u1))
      (ok credential-id)
    )
  )
)

(define-public (revoke-credential (credential-id uint))
  (match (map-get? credentials credential-id)
    credential
    (begin
      (asserts! (is-eq (get institution-principal credential) tx-sender) ERR_UNAUTHORIZED)
      (asserts! (not (get is-revoked credential)) ERR_CREDENTIAL_REVOKED)
      
      (map-set credentials credential-id (merge credential { is-revoked: true }))
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

(define-public (update-credential-metadata 
  (credential-id uint)
  (new-metadata-hash (buff 32))
)
  (match (map-get? credentials credential-id)
    credential
    (begin
      (asserts! (is-eq (get institution-principal credential) tx-sender) ERR_UNAUTHORIZED)
      (asserts! (not (get is-revoked credential)) ERR_CREDENTIAL_REVOKED)
      
      (map-set credentials credential-id (merge credential { metadata-hash: new-metadata-hash }))
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

;; Read-only functions - Verification
(define-read-only (verify-credential (credential-id uint))
  (match (map-get? credentials credential-id)
    credential
    (ok {
      is-valid: (and (not (get is-revoked credential)) 
                    (is-verified-institution (get institution-principal credential))),
      credential: credential
    })
    ERR_NOT_FOUND
  )
)

(define-read-only (get-credential-details (credential-id uint))
  (match (map-get? credentials credential-id)
    credential (ok credential)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-student-credentials (student principal))
  (ok (default-to (list) (map-get? student-credentials student)))
)

(define-read-only (get-institution-credentials (institution principal))
  (ok (default-to (list) (map-get? institution-credentials institution)))
)

(define-read-only (get-institution-details (institution principal))
  (match (map-get? institution-details institution)
    details (ok details)
    ERR_NOT_FOUND
  )
)

(define-read-only (is-institution-verified (institution principal))
  (ok (is-verified-institution institution))
)

;; Analytics functions
(define-read-only (get-total-credentials)
  (ok (var-get total-credentials))
)

(define-read-only (get-total-institutions)
  (ok (var-get total-institutions))
)

(define-read-only (get-contract-stats)
  (ok {
    total-credentials: (var-get total-credentials),
    total-institutions: (var-get total-institutions),
    next-credential-id: (var-get next-credential-id)
  })
)

(define-read-only (get-student-stats (student principal))
  (let ((student-creds (default-to (list) (map-get? student-credentials student))))
    (ok {
      total-credentials: (len student-creds),
      credentials: student-creds
    })
  )
)

(define-read-only (get-institution-stats (institution principal))
  (let ((institution-creds (default-to (list) (map-get? institution-credentials institution))))
    (ok {
      total-issued: (len institution-creds),
      is-verified: (is-verified-institution institution),
      credentials: institution-creds
    })
  )
)

;; Emergency functions
(define-public (emergency-revoke-credential (credential-id uint))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (match (map-get? credentials credential-id)
      credential
      (begin
        (map-set credentials credential-id (merge credential { is-revoked: true }))
        (ok true)
      )
      ERR_NOT_FOUND
    )
  )
)

(define-public (emergency-pause-institution (institution principal))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (is-verified-institution institution) ERR_NOT_FOUND)
    
    (map-set verified-institutions institution false)
    (ok true)
  )
)

;; Initialize contract
(begin
  (print "Academic Credential Verification Contract deployed successfully")
)
