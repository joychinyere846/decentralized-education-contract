;; Skill-based Certification System Smart Contract
;; This contract manages skill assessments, certifications, and competency tracking

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_NOT_FOUND (err u201))
(define-constant ERR_ALREADY_EXISTS (err u202))
(define-constant ERR_INVALID_PARAMS (err u203))
(define-constant ERR_INSUFFICIENT_SCORE (err u204))
(define-constant ERR_ASSESSMENT_INACTIVE (err u205))
(define-constant ERR_CERTIFICATION_EXPIRED (err u206))
(define-constant ERR_ALREADY_CERTIFIED (err u207))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Constants for scoring and validation
(define-constant MIN_PASSING_SCORE u70)
(define-constant MAX_SCORE u100)
(define-constant CERTIFICATION_DURATION u52560) ;; ~1 year in blocks

;; Data structures
(define-map skill-categories
  uint
  {
    category-id: uint,
    name: (string-ascii 64),
    description: (string-ascii 256),
    is-active: bool,
    created-by: principal,
    creation-date: uint
  }
)

(define-map skill-assessments
  uint
  {
    assessment-id: uint,
    category-id: uint,
    skill-name: (string-ascii 128),
    description: (string-ascii 512),
    difficulty-level: (string-ascii 16),
    passing-score: uint,
    max-attempts: uint,
    is-active: bool,
    created-by: principal,
    creation-date: uint,
    assessment-hash: (buff 32)
  }
)

(define-map user-assessments
  {user: principal, assessment-id: uint}
  {
    attempts: uint,
    best-score: uint,
    latest-score: uint,
    first-attempt-date: uint,
    latest-attempt-date: uint,
    is-certified: bool,
    certification-date: (optional uint)
  }
)

(define-map user-certifications
  {user: principal, assessment-id: uint}
  {
    certification-id: uint,
    user-principal: principal,
    assessment-id: uint,
    score: uint,
    certification-date: uint,
    expiry-date: uint,
    is-active: bool,
    metadata-hash: (buff 32)
  }
)

(define-map user-skills principal (list 100 uint))
(define-map assessment-takers uint (list 500 principal))

;; Variables
(define-data-var next-category-id uint u1)
(define-data-var next-assessment-id uint u1)
(define-data-var next-certification-id uint u1)
(define-data-var total-categories uint u0)
(define-data-var total-assessments uint u0)
(define-data-var total-certifications uint u0)

;; Private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (increment-category-id)
  (let ((current-id (var-get next-category-id)))
    (var-set next-category-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-assessment-id)
  (let ((current-id (var-get next-assessment-id)))
    (var-set next-assessment-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-certification-id)
  (let ((current-id (var-get next-certification-id)))
    (var-set next-certification-id (+ current-id u1))
    current-id
  )
)

(define-private (is-valid-score (score uint))
  (and (<= score MAX_SCORE) (>= score u0))
)

(define-private (is-passing-score (score uint) (required-score uint))
  (>= score required-score)
)

(define-private (calculate-expiry-date (certification-date uint))
  (+ certification-date CERTIFICATION_DURATION)
)

(define-private (is-certification-valid (expiry-date uint))
  (> expiry-date block-height)
)

;; Public functions - Category Management
(define-public (create-skill-category 
  (name (string-ascii 64))
  (description (string-ascii 256))
)
  (let ((category-id (increment-category-id)))
    (begin
      (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
      (asserts! (> (len name) u0) ERR_INVALID_PARAMS)
      (asserts! (> (len description) u0) ERR_INVALID_PARAMS)
      
      (map-set skill-categories category-id {
        category-id: category-id,
        name: name,
        description: description,
        is-active: true,
        created-by: tx-sender,
        creation-date: block-height
      })
      (var-set total-categories (+ (var-get total-categories) u1))
      (ok category-id)
    )
  )
)

(define-public (toggle-category-status (category-id uint))
  (match (map-get? skill-categories category-id)
    category
    (begin
      (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
      (map-set skill-categories category-id (merge category { is-active: (not (get is-active category)) }))
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

;; Public functions - Assessment Management
(define-public (create-skill-assessment
  (category-id uint)
  (skill-name (string-ascii 128))
  (description (string-ascii 512))
  (difficulty-level (string-ascii 16))
  (passing-score uint)
  (max-attempts uint)
  (assessment-hash (buff 32))
)
  (let ((assessment-id (increment-assessment-id)))
    (begin
      (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
      (asserts! (is-some (map-get? skill-categories category-id)) ERR_NOT_FOUND)
      (asserts! (> (len skill-name) u0) ERR_INVALID_PARAMS)
      (asserts! (> (len description) u0) ERR_INVALID_PARAMS)
      (asserts! (>= passing-score MIN_PASSING_SCORE) ERR_INVALID_PARAMS)
      (asserts! (<= passing-score MAX_SCORE) ERR_INVALID_PARAMS)
      (asserts! (> max-attempts u0) ERR_INVALID_PARAMS)
      
      (map-set skill-assessments assessment-id {
        assessment-id: assessment-id,
        category-id: category-id,
        skill-name: skill-name,
        description: description,
        difficulty-level: difficulty-level,
        passing-score: passing-score,
        max-attempts: max-attempts,
        is-active: true,
        created-by: tx-sender,
        creation-date: block-height,
        assessment-hash: assessment-hash
      })
      (var-set total-assessments (+ (var-get total-assessments) u1))
      (ok assessment-id)
    )
  )
)

(define-public (deactivate-assessment (assessment-id uint))
  (match (map-get? skill-assessments assessment-id)
    assessment
    (begin
      (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
      (map-set skill-assessments assessment-id (merge assessment { is-active: false }))
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

;; Public functions - Taking Assessments
(define-public (take-assessment (assessment-id uint) (score uint))
  (match (map-get? skill-assessments assessment-id)
    assessment
    (let (
      (user-assessment-key {user: tx-sender, assessment-id: assessment-id})
      (existing-attempt (map-get? user-assessments user-assessment-key))
      (current-attempts (match existing-attempt attempt (get attempts attempt) u0))
      (current-best-score (match existing-attempt attempt (get best-score attempt) u0))
      (current-takers (default-to (list) (map-get? assessment-takers assessment-id)))
      (current-user-skills (default-to (list) (map-get? user-skills tx-sender)))
    )
      (begin
        (asserts! (get is-active assessment) ERR_ASSESSMENT_INACTIVE)
        (asserts! (is-valid-score score) ERR_INVALID_PARAMS)
        (asserts! (< current-attempts (get max-attempts assessment)) ERR_INVALID_PARAMS)
        
        ;; Update user assessment record
        (map-set user-assessments user-assessment-key {
          attempts: (+ current-attempts u1),
          best-score: (if (> score current-best-score) score current-best-score),
          latest-score: score,
          first-attempt-date: (match existing-attempt attempt (get first-attempt-date attempt) block-height),
          latest-attempt-date: block-height,
          is-certified: (or 
            (match existing-attempt attempt (get is-certified attempt) false)
            (is-passing-score score (get passing-score assessment))
          ),
          certification-date: (if (is-passing-score score (get passing-score assessment)) (some block-height) none)
        })
        
        ;; Add user to assessment takers if first attempt
        (if (is-eq current-attempts u0)
          (map-set assessment-takers assessment-id 
            (unwrap! (as-max-len? (append current-takers tx-sender) u500) ERR_INVALID_PARAMS))
          true
        )
        
        ;; Issue certification if passing score achieved and not already certified
        (if (and 
              (is-passing-score score (get passing-score assessment))
              (is-none (map-get? user-certifications {user: tx-sender, assessment-id: assessment-id}))
            )
          (let ((certification-id (increment-certification-id)))
            (begin
              (map-set user-certifications {user: tx-sender, assessment-id: assessment-id} {
                certification-id: certification-id,
                user-principal: tx-sender,
                assessment-id: assessment-id,
                score: score,
                certification-date: block-height,
                expiry-date: (calculate-expiry-date block-height),
                is-active: true,
                metadata-hash: 0x0000000000000000000000000000000000000000000000000000000000000000
              })
              
              (map-set user-skills tx-sender 
                (unwrap! (as-max-len? (append current-user-skills assessment-id) u100) ERR_INVALID_PARAMS))
              
              (var-set total-certifications (+ (var-get total-certifications) u1))
            )
          )
          true
        )
        
        (ok score)
      )
    )
    ERR_NOT_FOUND
  )
)

(define-public (renew-certification (assessment-id uint) (new-score uint))
  (let ((certification-key {user: tx-sender, assessment-id: assessment-id}))
    (match (map-get? user-certifications certification-key)
      certification
      (match (map-get? skill-assessments assessment-id)
        assessment
        (begin
          (asserts! (is-passing-score new-score (get passing-score assessment)) ERR_INSUFFICIENT_SCORE)
          (asserts! (get is-active assessment) ERR_ASSESSMENT_INACTIVE)
          
          (map-set user-certifications certification-key (merge certification {
            score: new-score,
            certification-date: block-height,
            expiry-date: (calculate-expiry-date block-height),
            is-active: true
          }))
          (ok true)
        )
        ERR_NOT_FOUND
      )
      ERR_NOT_FOUND
    )
  )
)

;; Read-only functions
(define-read-only (get-skill-category (category-id uint))
  (match (map-get? skill-categories category-id)
    category (ok category)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-skill-assessment (assessment-id uint))
  (match (map-get? skill-assessments assessment-id)
    assessment (ok assessment)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-user-assessment-record (user principal) (assessment-id uint))
  (match (map-get? user-assessments {user: user, assessment-id: assessment-id})
    record (ok record)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-user-certification (user principal) (assessment-id uint))
  (match (map-get? user-certifications {user: user, assessment-id: assessment-id})
    certification (ok certification)
    ERR_NOT_FOUND
  )
)

(define-read-only (verify-user-certification (user principal) (assessment-id uint))
  (match (map-get? user-certifications {user: user, assessment-id: assessment-id})
    certification 
    (ok {
      is-valid: (and 
        (get is-active certification)
        (is-certification-valid (get expiry-date certification))
      ),
      certification: certification
    })
    ERR_NOT_FOUND
  )
)

(define-read-only (get-user-skills (user principal))
  (ok (default-to (list) (map-get? user-skills user)))
)

(define-read-only (get-assessment-takers (assessment-id uint))
  (ok (default-to (list) (map-get? assessment-takers assessment-id)))
)

(define-read-only (get-user-skill-summary (user principal))
  (let ((user-skill-list (default-to (list) (map-get? user-skills user))))
    (ok {
      total-skills: (len user-skill-list),
      skill-assessments: user-skill-list
    })
  )
)

(define-read-only (get-assessment-statistics (assessment-id uint))
  (let ((takers-list (default-to (list) (map-get? assessment-takers assessment-id))))
    (ok {
      total-takers: (len takers-list),
      assessment-takers: takers-list
    })
  )
)

(define-read-only (get-assessments-by-category (category-id uint))
  (ok category-id) ;; Simplified implementation - in production, would filter assessments by category
)

(define-read-only (get-user-certifications-by-status (user principal) (active-only bool))
  (let ((user-skill-list (default-to (list) (map-get? user-skills user))))
    (ok user-skill-list) ;; Always return the skill list regardless of active-only flag
  )
)

;; Analytics functions
(define-read-only (get-contract-stats)
  (ok {
    total-categories: (var-get total-categories),
    total-assessments: (var-get total-assessments),
    total-certifications: (var-get total-certifications),
    next-category-id: (var-get next-category-id),
    next-assessment-id: (var-get next-assessment-id),
    next-certification-id: (var-get next-certification-id)
  })
)

(define-read-only (get-category-stats (category-id uint))
  (match (map-get? skill-categories category-id)
    category (ok {
      category: category,
      is-active: (get is-active category)
    })
    ERR_NOT_FOUND
  )
)

;; Emergency functions
(define-public (emergency-deactivate-assessment (assessment-id uint))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (match (map-get? skill-assessments assessment-id)
      assessment
      (begin
        (map-set skill-assessments assessment-id (merge assessment { is-active: false }))
        (ok true)
      )
      ERR_NOT_FOUND
    )
  )
)

(define-public (emergency-revoke-certification (user principal) (assessment-id uint))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (match (map-get? user-certifications {user: user, assessment-id: assessment-id})
      certification
      (begin
        (map-set user-certifications {user: user, assessment-id: assessment-id} 
          (merge certification { is-active: false }))
        (ok true)
      )
      ERR_NOT_FOUND
    )
  )
)

;; Initialize contract
(begin
  (print "Skill-based Certification System Contract deployed successfully")
)
