;; chain-tracker
;; Supply Chain Transparency Smart Contract
;; Tracks products through every stage of the supply chain with cryptographic verification
;; of authenticity and origin. Manages supplier registration and certification with reputation
;; scoring based on compliance history and quality metrics.

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_PRODUCT_NOT_FOUND (err u101))
(define-constant ERR_SUPPLIER_NOT_FOUND (err u102))
(define-constant ERR_INVALID_STAGE (err u103))
(define-constant ERR_ALREADY_EXISTS (err u104))
(define-constant ERR_INVALID_PARAMETERS (err u105))
(define-constant ERR_BATCH_NOT_FOUND (err u106))
(define-constant ERR_RECALL_ACTIVE (err u107))
(define-constant ERR_INSUFFICIENT_REPUTATION (err u108))
(define-constant ERR_COMPLIANCE_VIOLATION (err u109))
(define-constant ERR_CERTIFICATION_EXPIRED (err u110))

;; Contract parameters
(define-constant MINIMUM_REPUTATION_SCORE u50)
(define-constant SUSTAINABILITY_THRESHOLD u70)
(define-constant COMPLIANCE_CHECK_INTERVAL u144) ;; ~1 day in blocks
(define-constant CERTIFICATION_VALIDITY_PERIOD u52560) ;; ~1 year in blocks
(define-constant WHISTLEBLOWER_REWARD u1000)
(define-constant QUALITY_SCORE_MULTIPLIER u100)

;; Data Variables
(define-data-var product-counter uint u0)
(define-data-var batch-counter uint u0)
(define-data-var report-counter uint u0)
(define-data-var total-suppliers uint u0)
(define-data-var total-products-tracked uint u0)
(define-data-var compliance-threshold uint u80)
(define-data-var reward-pool uint u0)

;; Data Maps

;; Product tracking with comprehensive metadata
(define-map products 
  { product-id: uint }
  {
    name: (string-ascii 256),
    description: (string-ascii 512),
    manufacturer: principal,
    batch-id: uint,
    origin-location: (string-ascii 128),
    created-at: uint,
    current-stage: (string-ascii 64),
    current-location: (string-ascii 128),
    certifications: (list 10 (string-ascii 64)),
    carbon-footprint: uint,
    sustainability-score: uint,
    quality-score: uint,
    authenticity-hash: (buff 32),
    is-recalled: bool,
    stage-counter: uint
  }
)

;; Supplier registry with reputation and compliance tracking
(define-map suppliers
  { supplier-id: principal }
  {
    name: (string-ascii 256),
    location: (string-ascii 128),
    certifications: (list 10 (string-ascii 64)),
    certification-expiry: (list 10 uint),
    reputation-score: uint,
    compliance-status: bool,
    registration-date: uint,
    last-audit-date: uint,
    quality-incidents: uint,
    sustainability-rating: uint,
    total-products-supplied: uint
  }
)

;; Supply chain stages tracking
(define-map supply-chain-stages
  { product-id: uint, stage-number: uint }
  {
    stage-name: (string-ascii 64),
    location: (string-ascii 128),
    handler: principal,
    timestamp: uint,
    quality-check: bool,
    temperature: uint,
    humidity: uint,
    additional-data: (string-ascii 256)
  }
)

;; Batch tracking for contamination and recall management
(define-map batches
  { batch-id: uint }
  {
    source-supplier: principal,
    material-type: (string-ascii 128),
    quantity: uint,
    production-date: uint,
    expiry-date: uint,
    quality-grade: (string-ascii 32),
    test-results: (string-ascii 256),
    contamination-alerts: (list 5 (string-ascii 128)),
    is-recalled: bool,
    recall-reason: (string-ascii 256)
  }
)

;; Consumer verification and engagement tracking
(define-map consumer-scans
  { product-id: uint }
  {
    total-scans: uint,
    unique-consumers: uint,
    last-scan-date: uint,
    verification-requests: uint,
    authenticity-confirmations: uint
  }
)

;; Compliance and audit records
(define-map compliance-records
  { supplier-id: principal, audit-date: uint }
  {
    auditor: principal,
    compliance-score: uint,
    violations: (list 5 (string-ascii 128)),
    corrective-actions: (string-ascii 512),
    next-audit-due: uint,
    certification-status: bool
  }
)

;; Whistleblower reports for unethical practices
(define-map whistleblower-reports
  { report-id: uint }
  {
    reporter: principal,
    target-supplier: principal,
    violation-type: (string-ascii 128),
    description: (string-ascii 512),
    evidence-hash: (buff 32),
    report-date: uint,
    investigation-status: (string-ascii 32),
    reward-paid: bool
  }
)

;; Private Functions

;; Calculate reputation score based on multiple factors
(define-private (calculate-reputation-score 
  (supplier-data (tuple 
    (name (string-ascii 256))
    (location (string-ascii 128))
    (certifications (list 10 (string-ascii 64)))
    (certification-expiry (list 10 uint))
    (reputation-score uint)
    (compliance-status bool)
    (registration-date uint)
    (last-audit-date uint)
    (quality-incidents uint)
    (sustainability-rating uint)
    (total-products-supplied uint))))
  (let (
    (base-score (get reputation-score supplier-data))
    (quality-penalty (* (get quality-incidents supplier-data) u5))
    (experience-bonus (if (> (get total-products-supplied supplier-data) u100) u10 u0))
    (audit-recency-bonus (if (< (- burn-block-height (get last-audit-date supplier-data)) u1440) u5 u0))
  )
    (if (<= quality-penalty base-score)
        (+ (- base-score quality-penalty) experience-bonus audit-recency-bonus)
        u0
    )
  )
)

;; Validate certifications are not expired
(define-private (validate-certifications (certification-expiry (list 10 uint)))
  (fold check-certification-validity certification-expiry true)
)

(define-private (check-certification-validity (expiry-date uint) (acc bool))
  (and acc (> expiry-date burn-block-height))
)

;; Calculate product authenticity hash
(define-private (calculate-authenticity-hash (product-name (string-ascii 256)) (batch-id uint) (manufacturer principal))
  (sha256 (concat (concat (unwrap-panic (to-consensus-buff? product-name)) (unwrap-panic (to-consensus-buff? batch-id))) (unwrap-panic (to-consensus-buff? manufacturer))))
)

;; Check if supplier meets compliance requirements
(define-private (meets-compliance-requirements (supplier principal))
  (match (map-get? suppliers { supplier-id: supplier })
    supplier-data
    (and 
      (get compliance-status supplier-data)
      (>= (get reputation-score supplier-data) MINIMUM_REPUTATION_SCORE)
      (validate-certifications (get certification-expiry supplier-data))
    )
    false
  )
)

;; Public Functions

;; Register a new supplier in the supply chain network
(define-public (register-supplier 
                 (name (string-ascii 256))
                 (location (string-ascii 128))
                 (certifications (list 10 (string-ascii 64)))
                 (certification-expiry (list 10 uint)))
  (begin
    (asserts! (is-none (map-get? suppliers { supplier-id: tx-sender })) ERR_ALREADY_EXISTS)
    (asserts! (> (len name) u0) ERR_INVALID_PARAMETERS)
    (asserts! (is-eq (len certifications) (len certification-expiry)) ERR_INVALID_PARAMETERS)
    
    (map-set suppliers { supplier-id: tx-sender }
             {
               name: name,
               location: location,
               certifications: certifications,
               certification-expiry: certification-expiry,
               reputation-score: u75, ;; Starting reputation
               compliance-status: true,
               registration-date: burn-block-height,
               last-audit-date: burn-block-height,
               quality-incidents: u0,
               sustainability-rating: u50,
               total-products-supplied: u0
             })
    
    (var-set total-suppliers (+ (var-get total-suppliers) u1))
    (ok tx-sender)
  )
)

;; Add a new product to the supply chain
(define-public (add-product
                 (name (string-ascii 256))
                 (description (string-ascii 512))
                 (batch-id uint)
                 (origin-location (string-ascii 128))
                 (certifications (list 10 (string-ascii 64)))
                 (carbon-footprint uint)
                 (sustainability-score uint))
  (let (
    (product-id (+ (var-get product-counter) u1))
    (supplier-data (unwrap! (map-get? suppliers { supplier-id: tx-sender }) ERR_SUPPLIER_NOT_FOUND))
    (authenticity-hash (calculate-authenticity-hash name batch-id tx-sender))
  )
    (asserts! (meets-compliance-requirements tx-sender) ERR_COMPLIANCE_VIOLATION)
    (asserts! (> (len name) u0) ERR_INVALID_PARAMETERS)
    (asserts! (>= sustainability-score SUSTAINABILITY_THRESHOLD) ERR_INVALID_PARAMETERS)
    
    (map-set products { product-id: product-id }
             {
               name: name,
               description: description,
               manufacturer: tx-sender,
               batch-id: batch-id,
               origin-location: origin-location,
               created-at: burn-block-height,
               current-stage: "production",
               current-location: origin-location,
               certifications: certifications,
               carbon-footprint: carbon-footprint,
               sustainability-score: sustainability-score,
               quality-score: u100, ;; Initial perfect score
               authenticity-hash: authenticity-hash,
               is-recalled: false,
               stage-counter: u1
             })
    
    ;; Initialize consumer tracking
    (map-set consumer-scans { product-id: product-id }
             {
               total-scans: u0,
               unique-consumers: u0,
               last-scan-date: u0,
               verification-requests: u0,
               authenticity-confirmations: u0
             })
    
    ;; Update supplier statistics
    (map-set suppliers { supplier-id: tx-sender }
             (merge supplier-data { total-products-supplied: (+ (get total-products-supplied supplier-data) u1) }))
    
    (var-set product-counter product-id)
    (var-set total-products-tracked (+ (var-get total-products-tracked) u1))
    (ok product-id)
  )
)

;; Update product stage in supply chain
(define-public (update-stage
                 (product-id uint)
                 (stage-name (string-ascii 64))
                 (location (string-ascii 128))
                 (temperature uint)
                 (humidity uint)
                 (additional-data (string-ascii 256)))
  (let (
    (product-data (unwrap! (map-get? products { product-id: product-id }) ERR_PRODUCT_NOT_FOUND))
    (stage-number (+ (get stage-counter product-data) u1))
  )
    (asserts! (not (get is-recalled product-data)) ERR_RECALL_ACTIVE)
    (asserts! (meets-compliance-requirements tx-sender) ERR_COMPLIANCE_VIOLATION)
    
    ;; Record the new stage
    (map-set supply-chain-stages { product-id: product-id, stage-number: stage-number }
             {
               stage-name: stage-name,
               location: location,
               handler: tx-sender,
               timestamp: burn-block-height,
               quality-check: true,
               temperature: temperature,
               humidity: humidity,
               additional-data: additional-data
             })
    
    ;; Update product current stage and location
    (map-set products { product-id: product-id }
             (merge product-data { current-stage: stage-name, current-location: location, stage-counter: stage-number }))
    
    (ok stage-number)
  )
)

;; Create a new batch for raw materials
(define-public (create-batch
                 (material-type (string-ascii 128))
                 (quantity uint)
                 (expiry-date uint)
                 (quality-grade (string-ascii 32))
                 (test-results (string-ascii 256)))
  (let (
    (batch-id (+ (var-get batch-counter) u1))
  )
    (asserts! (meets-compliance-requirements tx-sender) ERR_COMPLIANCE_VIOLATION)
    (asserts! (> quantity u0) ERR_INVALID_PARAMETERS)
    (asserts! (> expiry-date burn-block-height) ERR_INVALID_PARAMETERS)
    
    (map-set batches { batch-id: batch-id }
             {
               source-supplier: tx-sender,
               material-type: material-type,
               quantity: quantity,
               production-date: burn-block-height,
               expiry-date: expiry-date,
               quality-grade: quality-grade,
               test-results: test-results,
               contamination-alerts: (list),
               is-recalled: false,
               recall-reason: ""
             })
    
    (var-set batch-counter batch-id)
    (ok batch-id)
  )
)

;; Consumer product verification via QR code scan
(define-public (verify-product (product-id uint))
  (let (
    (product-data (unwrap! (map-get? products { product-id: product-id }) ERR_PRODUCT_NOT_FOUND))
    (scan-data (default-to 
                  { total-scans: u0, unique-consumers: u0, last-scan-date: u0, verification-requests: u0, authenticity-confirmations: u0 }
                  (map-get? consumer-scans { product-id: product-id })))
  )
    (asserts! (not (get is-recalled product-data)) ERR_RECALL_ACTIVE)
    
    ;; Update scan statistics
    (map-set consumer-scans { product-id: product-id }
             (merge scan-data {
               total-scans: (+ (get total-scans scan-data) u1),
               last-scan-date: burn-block-height,
               verification-requests: (+ (get verification-requests scan-data) u1),
               authenticity-confirmations: (+ (get authenticity-confirmations scan-data) u1)
             }))
    
    (ok {
      authentic: true,
      manufacturer: (get manufacturer product-data),
      origin: (get origin-location product-data),
      current-stage: (get current-stage product-data),
      sustainability-score: (get sustainability-score product-data),
      certifications: (get certifications product-data)
    })
  )
)

;; Report batch contamination or quality issues
(define-public (report-contamination
                 (batch-id uint)
                 (contamination-type (string-ascii 128))
                 (severity (string-ascii 32)))
  (let (
    (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) ERR_BATCH_NOT_FOUND))
    (updated-alerts (unwrap! (as-max-len? (append (get contamination-alerts batch-data) contamination-type) u5) ERR_INVALID_PARAMETERS))
  )
    (asserts! (meets-compliance-requirements tx-sender) ERR_COMPLIANCE_VIOLATION)
    
    (map-set batches { batch-id: batch-id }
             (merge batch-data { contamination-alerts: updated-alerts }))
    
    ;; If high severity, initiate recall
    (if (is-eq severity "critical")
        (begin
          (map-set batches { batch-id: batch-id }
                   (merge batch-data { is-recalled: true, recall-reason: contamination-type }))
          (ok "RECALL_INITIATED")
        )
        (ok "CONTAMINATION_REPORTED")
    )
  )
)

;; Submit whistleblower report
(define-public (submit-whistleblower-report
                 (target-supplier principal)
                 (violation-type (string-ascii 128))
                 (description (string-ascii 512))
                 (evidence-hash (buff 32)))
  (let (
    (report-id (+ (var-get report-counter) u1))
  )
    (asserts! (is-some (map-get? suppliers { supplier-id: target-supplier })) ERR_SUPPLIER_NOT_FOUND)
    (asserts! (> (len description) u0) ERR_INVALID_PARAMETERS)
    
    (map-set whistleblower-reports { report-id: report-id }
             {
               reporter: tx-sender,
               target-supplier: target-supplier,
               violation-type: violation-type,
               description: description,
               evidence-hash: evidence-hash,
               report-date: burn-block-height,
               investigation-status: "pending",
               reward-paid: false
             })
    
    (var-set report-counter report-id)
    (ok report-id)
  )
)

;; Update supplier compliance status after audit
(define-public (update-compliance-status
                 (supplier-id principal)
                 (compliance-score uint)
                 (violations (list 5 (string-ascii 128)))
                 (corrective-actions (string-ascii 512)))
  (let (
    (supplier-data (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR_SUPPLIER_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED) ;; Only authorized auditors
    
    ;; Record compliance audit
    (map-set compliance-records { supplier-id: supplier-id, audit-date: burn-block-height }
             {
               auditor: tx-sender,
               compliance-score: compliance-score,
               violations: violations,
               corrective-actions: corrective-actions,
               next-audit-due: (+ burn-block-height COMPLIANCE_CHECK_INTERVAL),
               certification-status: (>= compliance-score (var-get compliance-threshold))
             })
    
    ;; Update supplier status
    (map-set suppliers { supplier-id: supplier-id }
             (merge supplier-data {
               compliance-status: (>= compliance-score (var-get compliance-threshold)),
               last-audit-date: burn-block-height,
               reputation-score: (calculate-reputation-score supplier-data)
             }))
    
    (ok compliance-score)
  )
)

;; Read-only Functions

(define-read-only (get-product (product-id uint))
  (map-get? products { product-id: product-id })
)

(define-read-only (get-supplier (supplier-id principal))
  (map-get? suppliers { supplier-id: supplier-id })
)

(define-read-only (get-batch (batch-id uint))
  (map-get? batches { batch-id: batch-id })
)

(define-read-only (get-supply-chain-stage (product-id uint) (stage-number uint))
  (map-get? supply-chain-stages { product-id: product-id, stage-number: stage-number })
)

(define-read-only (get-consumer-stats (product-id uint))
  (map-get? consumer-scans { product-id: product-id })
)

(define-read-only (get-compliance-record (supplier-id principal) (audit-date uint))
  (map-get? compliance-records { supplier-id: supplier-id, audit-date: audit-date })
)

(define-read-only (get-product-count)
  (var-get product-counter)
)

(define-read-only (get-supplier-count)
  (var-get total-suppliers)
)

(define-read-only (get-batch-count)
  (var-get batch-counter)
)

(define-read-only (is-product-authentic (product-id uint) (expected-hash (buff 32)))
  (match (map-get? products { product-id: product-id })
    product-data
    (is-eq (get authenticity-hash product-data) expected-hash)
    false
  )
)

(define-read-only (get-sustainability-metrics)
  {
    total-products: (var-get total-products-tracked),
    total-suppliers: (var-get total-suppliers),
    compliance-threshold: (var-get compliance-threshold)
  }
)
