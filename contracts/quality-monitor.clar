;; Manufacturing Quality Monitor Contract
;; Monitors quality metrics and defect rates in real-time across production lines
;; Tracks quality standards compliance and generates quality alerts

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-ALREADY-EXISTS (err u101))
(define-constant ERR-NOT-FOUND (err u102))
(define-constant ERR-INVALID-THRESHOLD (err u103))
(define-constant ERR-INVALID-METRIC (err u104))
(define-constant ERR-BATCH-NOT-FOUND (err u105))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-METRIC-VALUE u10000) ;; Max metric value (100.00%)
(define-constant MIN-THRESHOLD u0)
(define-constant MAX-THRESHOLD u10000)

;; Data Variables
(define-data-var total-batches-tracked uint u0)
(define-data-var total-quality-checks uint u0)
(define-data-var global-defect-rate uint u0)

;; Data Maps
;; Production line quality metrics
(define-map quality-metrics
  { production-line: (string-ascii 50) }
  {
    current-quality-score: uint,
    defect-rate: uint,
    total-units-produced: uint,
    defective-units: uint,
    last-updated: uint,
    quality-threshold: uint,
    status: (string-ascii 20)
  }
)

;; Individual batch quality tracking
(define-map batch-quality
  { batch-id: (string-ascii 50) }
  {
    production-line: (string-ascii 50),
    quality-score: uint,
    defect-count: uint,
    total-units: uint,
    inspector: principal,
    timestamp: uint,
    passed-quality-check: bool,
    notes: (string-ascii 200)
  }
)

;; Quality thresholds per production line
(define-map quality-thresholds
  { production-line: (string-ascii 50) }
  {
    minimum-quality-score: uint,
    maximum-defect-rate: uint,
    alert-threshold: uint,
    created-by: principal,
    created-at: uint
  }
)

;; Quality alerts
(define-map quality-alerts
  { alert-id: uint }
  {
    production-line: (string-ascii 50),
    alert-type: (string-ascii 30),
    severity: (string-ascii 10),
    message: (string-ascii 200),
    triggered-at: uint,
    resolved: bool
  }
)

;; Alert counter
(define-data-var alert-counter uint u0)

;; Authorized quality inspectors
(define-map authorized-inspectors
  { inspector: principal }
  { authorized: bool, authorized-by: principal }
)

;; Private Functions

;; Calculate quality score based on defect rate
(define-private (calculate-quality-score (total-units uint) (defective-units uint))
  (if (is-eq total-units u0)
    u10000 ;; Perfect score if no units produced yet
    (let ((defect-rate (/ (* defective-units u10000) total-units)))
      (if (> defect-rate u10000)
        u0
        (- u10000 defect-rate)))))

;; Check if quality threshold is breached
(define-private (check-threshold-breach (production-line (string-ascii 50)) (quality-score uint))
  (match (map-get? quality-thresholds { production-line: production-line })
    threshold-info
    (< quality-score (get minimum-quality-score threshold-info))
    false))

;; Generate quality alert
(define-private (generate-quality-alert 
  (production-line (string-ascii 50))
  (alert-type (string-ascii 30))
  (severity (string-ascii 10))
  (message (string-ascii 200)))
  (let ((alert-id (+ (var-get alert-counter) u1)))
    (var-set alert-counter alert-id)
    (map-set quality-alerts
      { alert-id: alert-id }
      {
        production-line: production-line,
        alert-type: alert-type,
        severity: severity,
        message: message,
        triggered-at: block-height,
        resolved: false
      })
    (ok alert-id)))

;; Update global defect rate
(define-private (update-global-defect-rate)
  (let ((total-defects u0)
        (total-units u0))
    ;; In a real implementation, this would aggregate across all production lines
    (var-set global-defect-rate u0)
    (ok true)))

;; Public Functions

;; Register a new production line
(define-public (register-production-line 
  (production-line (string-ascii 50))
  (quality-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (and (>= quality-threshold MIN-THRESHOLD) (<= quality-threshold MAX-THRESHOLD)) ERR-INVALID-THRESHOLD)
    (asserts! (is-none (map-get? quality-metrics { production-line: production-line })) ERR-ALREADY-EXISTS)
    
    (map-set quality-metrics
      { production-line: production-line }
      {
        current-quality-score: u10000,
        defect-rate: u0,
        total-units-produced: u0,
        defective-units: u0,
        last-updated: block-height,
        quality-threshold: quality-threshold,
        status: "active"
      })
    
    (map-set quality-thresholds
      { production-line: production-line }
      {
        minimum-quality-score: quality-threshold,
        maximum-defect-rate: (- u10000 quality-threshold),
        alert-threshold: (- quality-threshold u500),
        created-by: tx-sender,
        created-at: block-height
      })
    
    (ok true)))

;; Record quality metrics for a production line
(define-public (record-quality-metric
  (production-line (string-ascii 50))
  (total-units uint)
  (defective-units uint))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) 
                  (default-to false (get authorized (map-get? authorized-inspectors { inspector: tx-sender })))) 
              ERR-UNAUTHORIZED)
    (asserts! (<= defective-units total-units) ERR-INVALID-METRIC)
    
    (match (map-get? quality-metrics { production-line: production-line })
      existing-metrics
      (let ((new-total-units (+ (get total-units-produced existing-metrics) total-units))
            (new-defective-units (+ (get defective-units existing-metrics) defective-units))
            (new-quality-score (calculate-quality-score new-total-units new-defective-units))
            (new-defect-rate (if (> new-total-units u0) (/ (* new-defective-units u10000) new-total-units) u0)))
        
        ;; Update metrics
        (map-set quality-metrics
          { production-line: production-line }
          {
            current-quality-score: new-quality-score,
            defect-rate: new-defect-rate,
            total-units-produced: new-total-units,
            defective-units: new-defective-units,
            last-updated: block-height,
            quality-threshold: (get quality-threshold existing-metrics),
            status: (get status existing-metrics)
          })
        
        ;; Check for threshold breach and generate alert if needed
        (if (check-threshold-breach production-line new-quality-score)
          (unwrap-panic (generate-quality-alert 
            production-line 
            "quality-breach" 
            "high" 
            "Quality score below threshold"))
          u0)
        
        (var-set total-quality-checks (+ (var-get total-quality-checks) u1))
        (ok true))
      ERR-NOT-FOUND)))

;; Record batch quality data
(define-public (record-batch-quality
  (batch-id (string-ascii 50))
  (production-line (string-ascii 50))
  (total-units uint)
  (defective-units uint)
  (notes (string-ascii 200)))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) 
                  (default-to false (get authorized (map-get? authorized-inspectors { inspector: tx-sender })))) 
              ERR-UNAUTHORIZED)
    (asserts! (<= defective-units total-units) ERR-INVALID-METRIC)
    (asserts! (is-none (map-get? batch-quality { batch-id: batch-id })) ERR-ALREADY-EXISTS)
    
    (let ((quality-score (calculate-quality-score total-units defective-units))
          (passed-check (match (map-get? quality-thresholds { production-line: production-line })
                          threshold (>= quality-score (get minimum-quality-score threshold))
                          true)))
      
      (map-set batch-quality
        { batch-id: batch-id }
        {
          production-line: production-line,
          quality-score: quality-score,
          defect-count: defective-units,
          total-units: total-units,
          inspector: tx-sender,
          timestamp: block-height,
          passed-quality-check: passed-check,
          notes: notes
        })
      
      (var-set total-batches-tracked (+ (var-get total-batches-tracked) u1))
      (ok passed-check))))

;; Set quality threshold for a production line
(define-public (set-quality-threshold
  (production-line (string-ascii 50))
  (threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (and (>= threshold MIN-THRESHOLD) (<= threshold MAX-THRESHOLD)) ERR-INVALID-THRESHOLD)
    
    (match (map-get? quality-thresholds { production-line: production-line })
      existing
      (begin
        (map-set quality-thresholds
          { production-line: production-line }
          {
            minimum-quality-score: threshold,
            maximum-defect-rate: (- u10000 threshold),
            alert-threshold: (- threshold u500),
            created-by: (get created-by existing),
            created-at: (get created-at existing)
          })
        (ok true))
      ERR-NOT-FOUND)))

;; Authorize quality inspector
(define-public (authorize-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set authorized-inspectors
      { inspector: inspector }
      { authorized: true, authorized-by: tx-sender })
    (ok true)))

;; Resolve quality alert
(define-public (resolve-alert (alert-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (match (map-get? quality-alerts { alert-id: alert-id })
      alert
      (begin
        (map-set quality-alerts
          { alert-id: alert-id }
          (merge alert { resolved: true }))
        (ok true))
      ERR-NOT-FOUND)))

;; Read-only functions

;; Get quality metrics for a production line
(define-read-only (get-quality-metrics (production-line (string-ascii 50)))
  (map-get? quality-metrics { production-line: production-line }))

;; Get batch quality data
(define-read-only (get-batch-quality (batch-id (string-ascii 50)))
  (map-get? batch-quality { batch-id: batch-id }))

;; Get quality threshold for production line
(define-read-only (get-quality-threshold (production-line (string-ascii 50)))
  (map-get? quality-thresholds { production-line: production-line }))

;; Get quality alert details
(define-read-only (get-quality-alert (alert-id uint))
  (map-get? quality-alerts { alert-id: alert-id }))

;; Get global statistics
(define-read-only (get-global-stats)
  {
    total-batches: (var-get total-batches-tracked),
    total-checks: (var-get total-quality-checks),
    global-defect-rate: (var-get global-defect-rate),
    total-alerts: (var-get alert-counter)
  })

;; Check if inspector is authorized
(define-read-only (is-authorized-inspector (inspector principal))
  (default-to false (get authorized (map-get? authorized-inspectors { inspector: inspector }))))
