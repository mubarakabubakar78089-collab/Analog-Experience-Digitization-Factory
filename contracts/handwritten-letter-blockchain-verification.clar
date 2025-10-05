;; Handwritten Letter Blockchain Verification
;; Authenticates the emotional value of physical correspondence through cryptographic validation
;; This contract provides blockchain-based verification for handwritten letters
;; and personal communications with tamper-proof validation system.

;; Constants
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_SIGNATURE (err u201))
(define-constant ERR_LETTER_NOT_FOUND (err u202))
(define-constant ERR_ALREADY_VERIFIED (err u203))
(define-constant ERR_INVALID_EMOTIONAL_VALUE (err u204))
(define-constant ERR_INSUFFICIENT_VERIFICATION_FEE (err u205))
(define-constant ERR_INVALID_CONTENT_HASH (err u206))
(define-constant ERR_VERIFICATION_EXPIRED (err u207))
(define-constant ERR_INVALID_HANDWRITING_SCORE (err u208))
(define-constant ERR_CONTENT_TOO_LARGE (err u209))

(define-constant VERIFICATION_FEE u500000) ;; 0.5 STX in microSTX
(define-constant MAX_EMOTIONAL_VALUE u10000)
(define-constant MIN_EMOTIONAL_VALUE u1)
(define-constant MAX_CONTENT_SIZE u2000)
(define-constant VERIFICATION_VALIDITY_PERIOD u5256000) ;; ~1 year in blocks
(define-constant MAX_HANDWRITING_SCORE u100)
(define-constant CONTRACT_OWNER tx-sender)

;; Data Variables
(define-data-var next-letter-id uint u1)
(define-data-var total-verified-letters uint u0)
(define-data-var total-verification-fees uint u0)
(define-data-var verification-authority principal tx-sender)

;; Data Maps
(define-map verified-letters
    { letter-id: uint }
    {
        author: principal,
        recipient: principal,
        content-hash: (buff 32),
        handwriting-hash: (buff 32),
        emotional-value: uint,
        handwriting-score: uint,
        verification-timestamp: uint,
        verification-block: uint,
        expiry-block: uint,
        is-authentic: bool,
        verification-fee-paid: uint,
        metadata: (string-utf8 500),
        letter-type: (string-ascii 20),
        witnesses: (list 5 principal)
    }
)

(define-map letter-authenticity-proofs
    { letter-id: uint }
    {
        digital-signature: (buff 65),
        handwriting-analysis: (string-utf8 1000),
        paper-analysis: (string-utf8 500),
        ink-analysis: (string-utf8 500),
        timestamp-proof: (buff 32),
        verification-method: (string-ascii 50)
    }
)

(define-map emotional-assessments
    { letter-id: uint, assessor: principal }
    {
        emotional-score: uint,
        sentiment-analysis: (string-utf8 200),
        assessment-timestamp: uint,
        confidence-level: uint
    }
)

(define-map verification-history
    { letter-id: uint }
    {
        verification-attempts: uint,
        successful-verifications: uint,
        failed-verifications: uint,
        last-verification-attempt: uint,
        verification-status: (string-ascii 20)
    }
)

(define-map author-statistics
    { author: principal }
    {
        total-letters: uint,
        verified-letters: uint,
        average-emotional-value: uint,
        average-handwriting-score: uint,
        reputation-score: uint,
        authenticity-rate: uint
    }
)

(define-map letter-relationships
    { letter-id: uint }
    {
        reply-to: (optional uint),
        is-part-of-series: bool,
        series-id: (optional uint),
        related-letters: (list 10 uint)
    }
)

;; Private Functions
(define-private (is-valid-emotional-value (value uint))
    (and (>= value MIN_EMOTIONAL_VALUE) (<= value MAX_EMOTIONAL_VALUE))
)

(define-private (is-valid-handwriting-score (score uint))
    (and (>= score u1) (<= score MAX_HANDWRITING_SCORE))
)

(define-private (calculate-verification-fee (emotional-value uint) (handwriting-score uint))
    ;; Higher emotional value and handwriting score = higher fee
    (+ VERIFICATION_FEE (/ (* emotional-value handwriting-score) u100))
)

(define-private (is-verification-authority (user principal))
    (is-eq user (var-get verification-authority))
)

(define-private (calculate-authenticity-score 
    (handwriting-score uint) 
    (emotional-value uint) 
    (witness-count uint)
)
    ;; Weighted formula for authenticity
    (let (
        (handwriting-weight (* handwriting-score u40))
        (emotional-weight (* emotional-value u30))
        (witness-weight (* witness-count u30))
    )
        (/ (+ handwriting-weight emotional-weight witness-weight) u100)
    )
)

(define-private (update-author-stats (author principal) (emotional-value uint) (handwriting-score uint))
    (let (
        (current-stats (default-to
            { total-letters: u0, verified-letters: u0, average-emotional-value: u0,
              average-handwriting-score: u0, reputation-score: u0, authenticity-rate: u0 }
            (map-get? author-statistics { author: author })
        ))
        (new-total (+ (get total-letters current-stats) u1))
        (new-verified (+ (get verified-letters current-stats) u1))
    )
        (map-set author-statistics
            { author: author }
            {
                total-letters: new-total,
                verified-letters: new-verified,
                average-emotional-value: (/ (+ (* (get average-emotional-value current-stats) 
                    (get verified-letters current-stats)) emotional-value) new-verified),
                average-handwriting-score: (/ (+ (* (get average-handwriting-score current-stats)
                    (get verified-letters current-stats)) handwriting-score) new-verified),
                reputation-score: (+ (get reputation-score current-stats) u25),
                authenticity-rate: (/ (* new-verified u100) new-total)
            }
        )
    )
)

(define-private (is-verification-expired (letter-id uint))
    (match (map-get? verified-letters { letter-id: letter-id })
        letter-data (> stacks-block-height (get expiry-block letter-data))
        true
    )
)

;; Public Functions
(define-public (submit-letter-for-verification
    (recipient principal)
    (content-hash (buff 32))
    (handwriting-hash (buff 32))
    (emotional-value uint)
    (handwriting-score uint)
    (metadata (string-utf8 500))
    (letter-type (string-ascii 20))
    (witnesses (list 5 principal))
)
    (let (
        (letter-id (var-get next-letter-id))
        (verification-fee (calculate-verification-fee emotional-value handwriting-score))
        (expiry-block (+ stacks-block-height VERIFICATION_VALIDITY_PERIOD))
    )
        (asserts! (is-valid-emotional-value emotional-value) ERR_INVALID_EMOTIONAL_VALUE)
        (asserts! (is-valid-handwriting-score handwriting-score) ERR_INVALID_HANDWRITING_SCORE)
        (asserts! (<= (len metadata) u500) ERR_CONTENT_TOO_LARGE)
        
        ;; Transfer verification fee
        (try! (stx-transfer? verification-fee tx-sender (as-contract tx-sender)))
        
        ;; Store letter data
        (map-set verified-letters
            { letter-id: letter-id }
            {
                author: tx-sender,
                recipient: recipient,
                content-hash: content-hash,
                handwriting-hash: handwriting-hash,
                emotional-value: emotional-value,
                handwriting-score: handwriting-score,
                verification-timestamp: (unwrap-panic (get-stacks-block-info? time stacks-block-height)),
                verification-block: stacks-block-height,
                expiry-block: expiry-block,
                is-authentic: false, ;; Will be set after verification
                verification-fee-paid: verification-fee,
                metadata: metadata,
                letter-type: letter-type,
                witnesses: witnesses
            }
        )
        
        ;; Initialize verification history
        (map-set verification-history
            { letter-id: letter-id }
            {
                verification-attempts: u1,
                successful-verifications: u0,
                failed-verifications: u0,
                last-verification-attempt: stacks-block-height,
                verification-status: "pending"
            }
        )
        
        ;; Update statistics
        (var-set next-letter-id (+ letter-id u1))
        (var-set total-verification-fees (+ (var-get total-verification-fees) verification-fee))
        
        (ok letter-id)
    )
)

(define-public (verify-letter-authenticity
    (letter-id uint)
    (digital-signature (buff 65))
    (handwriting-analysis (string-utf8 1000))
    (paper-analysis (string-utf8 500))
    (ink-analysis (string-utf8 500))
    (timestamp-proof (buff 32))
    (verification-method (string-ascii 50))
    (is-authentic bool)
)
    (let (
        (letter-data (unwrap! (map-get? verified-letters { letter-id: letter-id }) ERR_LETTER_NOT_FOUND))
        (history-data (unwrap! (map-get? verification-history { letter-id: letter-id }) ERR_LETTER_NOT_FOUND))
    )
        (asserts! (is-verification-authority tx-sender) ERR_UNAUTHORIZED)
        (asserts! (not (is-verification-expired letter-id)) ERR_VERIFICATION_EXPIRED)
        
        ;; Store authenticity proofs
        (map-set letter-authenticity-proofs
            { letter-id: letter-id }
            {
                digital-signature: digital-signature,
                handwriting-analysis: handwriting-analysis,
                paper-analysis: paper-analysis,
                ink-analysis: ink-analysis,
                timestamp-proof: timestamp-proof,
                verification-method: verification-method
            }
        )
        
        ;; Update letter with verification result
        (map-set verified-letters
            { letter-id: letter-id }
            (merge letter-data { is-authentic: is-authentic })
        )
        
        ;; Update verification history
        (map-set verification-history
            { letter-id: letter-id }
            {
                verification-attempts: (+ (get verification-attempts history-data) u1),
                successful-verifications: (if is-authentic 
                    (+ (get successful-verifications history-data) u1)
                    (get successful-verifications history-data)
                ),
                failed-verifications: (if (not is-authentic)
                    (+ (get failed-verifications history-data) u1)
                    (get failed-verifications history-data)
                ),
                last-verification-attempt: stacks-block-height,
                verification-status: (if is-authentic "verified" "rejected")
            }
        )
        
        ;; Update author statistics if authentic
        (if is-authentic
            (begin
                (update-author-stats 
                    (get author letter-data) 
                    (get emotional-value letter-data) 
                    (get handwriting-score letter-data)
                )
                (var-set total-verified-letters (+ (var-get total-verified-letters) u1))
            )
            true
        )
        
        (ok is-authentic)
    )
)

(define-public (assess-emotional-value
    (letter-id uint)
    (emotional-score uint)
    (sentiment-analysis (string-utf8 200))
    (confidence-level uint)
)
    (let ((letter-data (unwrap! (map-get? verified-letters { letter-id: letter-id }) ERR_LETTER_NOT_FOUND)))
        (asserts! (is-valid-emotional-value emotional-score) ERR_INVALID_EMOTIONAL_VALUE)
        (asserts! (<= confidence-level u100) ERR_INVALID_EMOTIONAL_VALUE)
        
        (map-set emotional-assessments
            { letter-id: letter-id, assessor: tx-sender }
            {
                emotional-score: emotional-score,
                sentiment-analysis: sentiment-analysis,
                assessment-timestamp: (unwrap-panic (get-stacks-block-info? time stacks-block-height)),
                confidence-level: confidence-level
            }
        )
        
        (ok true)
    )
)

(define-public (create-letter-series
    (letter-ids (list 10 uint))
    (series-name (string-utf8 100))
)
    (let ((series-id (var-get next-letter-id))) ;; Reuse counter for series ID
        ;; Verify all letters exist and belong to sender
        (asserts! (is-eq (len letter-ids) (len (filter check-letter-ownership letter-ids))) ERR_UNAUTHORIZED)
        
        ;; Update each letter to be part of series
        (map set-letter-series letter-ids)
        
        (ok series-id)
    )
)

(define-public (transfer-letter-ownership
    (letter-id uint)
    (new-owner principal)
)
    (let ((letter-data (unwrap! (map-get? verified-letters { letter-id: letter-id }) ERR_LETTER_NOT_FOUND)))
        (asserts! (is-eq tx-sender (get author letter-data)) ERR_UNAUTHORIZED)
        (asserts! (get is-authentic letter-data) ERR_UNAUTHORIZED)
        
        (map-set verified-letters
            { letter-id: letter-id }
            (merge letter-data { author: new-owner })
        )
        
        (ok true)
    )
)

(define-public (withdraw-verification-fees)
    (let ((balance (var-get total-verification-fees)))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (> balance u0) ERR_INSUFFICIENT_VERIFICATION_FEE)
        
        (try! (as-contract (stx-transfer? balance tx-sender CONTRACT_OWNER)))
        (var-set total-verification-fees u0)
        (ok balance)
    )
)

;; Helper functions for letter series
(define-private (check-letter-ownership (letter-id uint))
    (match (map-get? verified-letters { letter-id: letter-id })
        letter-data (is-eq tx-sender (get author letter-data))
        false
    )
)

(define-private (set-letter-series (letter-id uint))
    (match (map-get? letter-relationships { letter-id: letter-id })
        existing-rel (map-set letter-relationships
            { letter-id: letter-id }
            (merge existing-rel { is-part-of-series: true })
        )
        (map-set letter-relationships
            { letter-id: letter-id }
            {
                reply-to: none,
                is-part-of-series: true,
                series-id: none,
                related-letters: (list)
            }
        )
    )
)

;; Read-only Functions
(define-read-only (get-letter-info (letter-id uint))
    (map-get? verified-letters { letter-id: letter-id })
)

(define-read-only (get-authenticity-proof (letter-id uint))
    (map-get? letter-authenticity-proofs { letter-id: letter-id })
)

(define-read-only (get-emotional-assessment (letter-id uint) (assessor principal))
    (map-get? emotional-assessments { letter-id: letter-id, assessor: assessor })
)

(define-read-only (get-verification-history (letter-id uint))
    (map-get? verification-history { letter-id: letter-id })
)

(define-read-only (get-author-stats (author principal))
    (map-get? author-statistics { author: author })
)

(define-read-only (get-letter-relationships (letter-id uint))
    (map-get? letter-relationships { letter-id: letter-id })
)

(define-read-only (is-letter-authentic (letter-id uint))
    (match (map-get? verified-letters { letter-id: letter-id })
        letter-data (and (get is-authentic letter-data) (not (is-verification-expired letter-id)))
        false
    )
)

(define-read-only (get-total-verified-letters)
    (var-get total-verified-letters)
)

(define-read-only (get-verification-authority)
    (var-get verification-authority)
)

(define-read-only (calculate-letter-authenticity-score (letter-id uint))
    (match (map-get? verified-letters { letter-id: letter-id })
        letter-data 
        (calculate-authenticity-score 
            (get handwriting-score letter-data)
            (get emotional-value letter-data)
            (len (get witnesses letter-data))
        )
        u0
    )
)

