;; Sunset Compression Encoding Protocol
;; Captures the essence of natural beauty in lossy JPEG format for optimal sharing
;; This contract handles the digital encoding and compression of natural moments,
;; specifically optimized for sunset experiences.

;; Constants
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_QUALITY (err u101))
(define-constant ERR_INVALID_FORMAT (err u102))
(define-constant ERR_COMPRESSION_FAILED (err u103))
(define-constant ERR_NOT_FOUND (err u104))
(define-constant ERR_ALREADY_EXISTS (err u105))
(define-constant ERR_INSUFFICIENT_BALANCE (err u106))
(define-constant ERR_INVALID_COORDINATES (err u107))
(define-constant ERR_INVALID_TIMESTAMP (err u108))
(define-constant ERR_METADATA_TOO_LARGE (err u109))

(define-constant MAX_QUALITY u100)
(define-constant MIN_QUALITY u1)
(define-constant MAX_METADATA_SIZE u1000)
(define-constant COMPRESSION_FEE u1000000) ;; 1 STX in microSTX
(define-constant CONTRACT_OWNER tx-sender)

;; Data Variables
(define-data-var next-image-id uint u1)
(define-data-var total-compressed-images uint u0)
(define-data-var contract-balance uint u0)

;; Data Maps
(define-map compressed-images 
    { image-id: uint }
    {
        owner: principal,
        original-hash: (buff 32),
        compressed-hash: (buff 32),
        quality: uint,
        compression-ratio: uint,
        timestamp: uint,
        location: { latitude: int, longitude: int },
        metadata: (string-utf8 1000),
        is-sunset: bool,
        sharing-enabled: bool,
        views: uint,
        likes: uint
    }
)

(define-map image-sharing
    { image-id: uint, viewer: principal }
    { access-granted: bool, access-timestamp: uint }
)

(define-map user-statistics
    { user: principal }
    {
        total-images: uint,
        total-sunsets: uint,
        total-views-received: uint,
        total-likes-received: uint,
        reputation-score: uint
    }
)

(define-map quality-presets
    { preset-name: (string-ascii 20) }
    { quality: uint, description: (string-utf8 100) }
)

;; Initialize quality presets
(map-set quality-presets 
    { preset-name: "ultra-high" }
    { quality: u95, description: u"Maximum quality for professional use" }
)
(map-set quality-presets 
    { preset-name: "high" }
    { quality: u85, description: u"High quality for detailed viewing" }
)
(map-set quality-presets 
    { preset-name: "medium" }
    { quality: u70, description: u"Balanced quality and file size" }
)
(map-set quality-presets 
    { preset-name: "low" }
    { quality: u50, description: u"Optimized for fast sharing" }
)
(map-set quality-presets 
    { preset-name: "sunset-optimized" }
    { quality: u80, description: u"Specially tuned for sunset photography" }
)

;; Private Functions
(define-private (is-valid-quality (quality uint))
    (and (>= quality MIN_QUALITY) (<= quality MAX_QUALITY))
)

(define-private (is-valid-coordinates (lat int) (lon int))
    (and 
        (and (>= lat -90000000) (<= lat 90000000)) ;; Latitude in micro-degrees
        (and (>= lon -180000000) (<= lon 180000000)) ;; Longitude in micro-degrees
    )
)

(define-private (calculate-compression-ratio (original-size uint) (compressed-size uint))
    (if (> compressed-size u0)
        (/ (* original-size u100) compressed-size)
        u0
    )
)

(define-private (is-sunset-time (timestamp uint) (longitude int))
    ;; Simplified sunset detection based on timestamp and longitude
    ;; In a real implementation, this would use more sophisticated algorithms
    (let ((hour (mod (/ timestamp u3600) u24)))
        (and (>= hour u17) (<= hour u20)) ;; Approximate sunset hours (5 PM - 8 PM)
    )
)

(define-private (update-user-stats (user principal) (is-sunset bool))
    (let (
        (current-stats (default-to 
            { total-images: u0, total-sunsets: u0, total-views-received: u0, 
              total-likes-received: u0, reputation-score: u0 }
            (map-get? user-statistics { user: user })
        ))
    )
        (map-set user-statistics 
            { user: user }
            {
                total-images: (+ (get total-images current-stats) u1),
                total-sunsets: (if is-sunset 
                    (+ (get total-sunsets current-stats) u1)
                    (get total-sunsets current-stats)
                ),
                total-views-received: (get total-views-received current-stats),
                total-likes-received: (get total-likes-received current-stats),
                reputation-score: (+ (get reputation-score current-stats) u10)
            }
        )
    )
)

(define-private (calculate-fee (quality uint))
    ;; Higher quality = higher fee
    (/ (* COMPRESSION_FEE quality) u50)
)

;; Public Functions
(define-public (compress-image 
    (original-hash (buff 32))
    (compressed-hash (buff 32))
    (quality uint)
    (original-size uint)
    (compressed-size uint)
    (latitude int)
    (longitude int)
    (metadata (string-utf8 1000))
)
    (let (
        (image-id (var-get next-image-id))
        (timestamp (unwrap-panic (get-stacks-block-info? time stacks-block-height)))
        (is-sunset (is-sunset-time timestamp longitude))
        (compression-ratio (calculate-compression-ratio original-size compressed-size))
        (fee (calculate-fee quality))
    )
        (asserts! (is-valid-quality quality) ERR_INVALID_QUALITY)
        (asserts! (is-valid-coordinates latitude longitude) ERR_INVALID_COORDINATES)
        (asserts! (<= (len metadata) MAX_METADATA_SIZE) ERR_METADATA_TOO_LARGE)
        (asserts! (is-none (map-get? compressed-images { image-id: image-id })) ERR_ALREADY_EXISTS)
        
        ;; Transfer fee to contract
        (try! (stx-transfer? fee tx-sender (as-contract tx-sender)))
        
        ;; Store compressed image data
        (map-set compressed-images
            { image-id: image-id }
            {
                owner: tx-sender,
                original-hash: original-hash,
                compressed-hash: compressed-hash,
                quality: quality,
                compression-ratio: compression-ratio,
                timestamp: timestamp,
                location: { latitude: latitude, longitude: longitude },
                metadata: metadata,
                is-sunset: is-sunset,
                sharing-enabled: true,
                views: u0,
                likes: u0
            }
        )
        
        ;; Update statistics
        (update-user-stats tx-sender is-sunset)
        (var-set next-image-id (+ image-id u1))
        (var-set total-compressed-images (+ (var-get total-compressed-images) u1))
        (var-set contract-balance (+ (var-get contract-balance) fee))
        
        (ok image-id)
    )
)

(define-public (grant-sharing-access (image-id uint) (viewer principal))
    (let ((image-data (unwrap! (map-get? compressed-images { image-id: image-id }) ERR_NOT_FOUND)))
        (asserts! (is-eq tx-sender (get owner image-data)) ERR_UNAUTHORIZED)
        (asserts! (get sharing-enabled image-data) ERR_UNAUTHORIZED)
        
        (map-set image-sharing
            { image-id: image-id, viewer: viewer }
            { 
                access-granted: true,
                access-timestamp: (unwrap-panic (get-stacks-block-info? time stacks-block-height))
            }
        )
        (ok true)
    )
)

(define-public (view-image (image-id uint))
    (let (
        (image-data (unwrap! (map-get? compressed-images { image-id: image-id }) ERR_NOT_FOUND))
        (access-data (map-get? image-sharing { image-id: image-id, viewer: tx-sender }))
    )
        (asserts! 
            (or 
                (is-eq tx-sender (get owner image-data))
                (and (is-some access-data) (get access-granted (unwrap-panic access-data)))
                (get sharing-enabled image-data)
            )
            ERR_UNAUTHORIZED
        )
        
        ;; Increment view count
        (map-set compressed-images
            { image-id: image-id }
            (merge image-data { views: (+ (get views image-data) u1) })
        )
        
        (ok image-data)
    )
)

(define-public (like-image (image-id uint))
    (let ((image-data (unwrap! (map-get? compressed-images { image-id: image-id }) ERR_NOT_FOUND)))
        (asserts! (not (is-eq tx-sender (get owner image-data))) ERR_UNAUTHORIZED)
        
        ;; Increment like count
        (map-set compressed-images
            { image-id: image-id }
            (merge image-data { likes: (+ (get likes image-data) u1) })
        )
        
        ;; Update owner's reputation
        (let (
            (owner (get owner image-data))
            (owner-stats (default-to 
                { total-images: u0, total-sunsets: u0, total-views-received: u0, 
                  total-likes-received: u0, reputation-score: u0 }
                (map-get? user-statistics { user: owner })
            ))
        )
            (map-set user-statistics
                { user: owner }
                (merge owner-stats { 
                    total-likes-received: (+ (get total-likes-received owner-stats) u1),
                    reputation-score: (+ (get reputation-score owner-stats) u5)
                })
            )
        )
        
        (ok true)
    )
)

(define-public (toggle-sharing (image-id uint))
    (let ((image-data (unwrap! (map-get? compressed-images { image-id: image-id }) ERR_NOT_FOUND)))
        (asserts! (is-eq tx-sender (get owner image-data)) ERR_UNAUTHORIZED)
        
        (map-set compressed-images
            { image-id: image-id }
            (merge image-data { sharing-enabled: (not (get sharing-enabled image-data)) })
        )
        (ok (not (get sharing-enabled image-data)))
    )
)

(define-public (withdraw-fees)
    (let ((balance (var-get contract-balance)))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (> balance u0) ERR_INSUFFICIENT_BALANCE)
        
        (try! (as-contract (stx-transfer? balance tx-sender CONTRACT_OWNER)))
        (var-set contract-balance u0)
        (ok balance)
    )
)

;; Read-only functions
(define-read-only (get-image-info (image-id uint))
    (map-get? compressed-images { image-id: image-id })
)

(define-read-only (get-user-stats (user principal))
    (map-get? user-statistics { user: user })
)

(define-read-only (get-quality-preset (preset-name (string-ascii 20)))
    (map-get? quality-presets { preset-name: preset-name })
)

(define-read-only (get-total-images)
    (var-get total-compressed-images)
)

(define-read-only (get-contract-balance)
    (var-get contract-balance)
)

(define-read-only (has-sharing-access (image-id uint) (viewer principal))
    (let (
        (image-data (map-get? compressed-images { image-id: image-id }))
        (access-data (map-get? image-sharing { image-id: image-id, viewer: viewer }))
    )
        (if (is-some image-data)
            (or 
                (is-eq viewer (get owner (unwrap-panic image-data)))
                (and (is-some access-data) (get access-granted (unwrap-panic access-data)))
                (get sharing-enabled (unwrap-panic image-data))
            )
            false
        )
    )
)

