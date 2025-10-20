;; Manufacturing Supplier Tracker Contract
;; Tracks supplier performance and material quality across the supply chain
;; Records supplier certifications and compliance status with performance analytics

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-SUPPLIER-EXISTS (err u201))
(define-constant ERR-SUPPLIER-NOT-FOUND (err u202))
(define-constant ERR-INVALID-RATING (err u203))
(define-constant ERR-INVALID-QUALITY (err u204))
(define-constant ERR-MATERIAL-NOT-FOUND (err u205))
(define-constant ERR-CERTIFICATION-EXISTS (err u206))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-RATING u0)
(define-constant MAX-RATING u10000) ;; Rating scale 0-100.00
(define-constant MIN-QUALITY u0)
(define-constant MAX-QUALITY u10000) ;; Quality scale 0-100.00
(define-constant CERTIFICATION-VALIDITY-PERIOD u52560) ;; ~1 year in blocks

;; Data Variables
(define-data-var total-suppliers uint u0)
(define-data-var total-material-deliveries uint u0)
(define-data-var total-certifications uint u0)
(define-data-var supplier-id-counter uint u0)

;; Data Maps

;; Supplier registry and performance tracking
(define-map suppliers
  { supplier-id: uint }
  {
    supplier-name: (string-ascii 100),
    contact-info: (string-ascii 200),
    overall-rating: uint,
    total-deliveries: uint,
    on-time-deliveries: uint,
    quality-score: uint,
    certification-status: (string-ascii 20),
    registered-by: principal,
    registration-date: uint,
    last-updated: uint,
    status: (string-ascii 20)
  }
)

;; Supplier name to ID mapping for easy lookup
(define-map supplier-name-to-id
  { supplier-name: (string-ascii 100) }
  { supplier-id: uint }
)

;; Material quality tracking by delivery
(define-map material-deliveries
  { delivery-id: (string-ascii 50) }
  {
    supplier-id: uint,
    material-type: (string-ascii 50),
    quantity-delivered: uint,
    quality-score: uint,
    defect-rate: uint,
    delivery-date: uint,
    on-time: bool,
    inspector: principal,
    inspection-notes: (string-ascii 300),
    batch-number: (string-ascii 50),
    passed-inspection: bool
  }
)

;; Supplier certifications
(define-map supplier-certifications
  { certification-id: uint }
  {
    supplier-id: uint,
    certification-type: (string-ascii 50),
    certification-body: (string-ascii 100),
    issue-date: uint,
    expiry-date: uint,
    certificate-number: (string-ascii 100),
    verified-by: principal,
    status: (string-ascii 20)
  }
)

;; Certification counter
(define-data-var certification-counter uint u0)

;; Supplier compliance tracking
(define-map supplier-compliance
  { supplier-id: uint }
  {
    regulatory-compliance: bool,
    safety-compliance: bool,
    quality-compliance: bool,
    environmental-compliance: bool,
    last-audit-date: uint,
    next-audit-date: uint,
    compliance-score: uint,
    violations-count: uint
  }
)

;; Material quality standards
(define-map material-standards
  { material-type: (string-ascii 50) }
  {
    minimum-quality-score: uint,
    maximum-defect-rate: uint,
    required-certifications: (list 5 (string-ascii 50)),
    created-by: principal,
    created-at: uint
  }
)

;; Authorized personnel for supplier management
(define-map authorized-managers
  { manager: principal }
  { authorized: bool, authorized-by: principal }
)

;; Private Functions

;; Calculate overall supplier rating based on performance metrics
(define-private (calculate-supplier-rating 
  (total-deliveries uint) 
  (on-time-deliveries uint) 
  (quality-score uint)
  (compliance-score uint))
  (if (is-eq total-deliveries u0)
    u10000 ;; Perfect score for new suppliers
    (let ((on-time-rate (/ (* on-time-deliveries u10000) total-deliveries))
          (weighted-quality (* quality-score u4)) ;; 40% weight
          (weighted-on-time (* on-time-rate u3)) ;; 30% weight
          (weighted-compliance (* compliance-score u3))) ;; 30% weight
      (/ (+ weighted-quality weighted-on-time weighted-compliance) u10))))

;; Check if material meets quality standards
(define-private (meets-quality-standards 
  (material-type (string-ascii 50)) 
  (quality-score uint) 
  (defect-rate uint))
  (match (map-get? material-standards { material-type: material-type })
    standards
    (and (>= quality-score (get minimum-quality-score standards))
         (<= defect-rate (get maximum-defect-rate standards)))
    true)) ;; No standards defined, pass by default

;; Update supplier performance metrics
(define-private (update-supplier-performance (supplier-id uint) (on-time bool) (quality-score uint))
  (match (map-get? suppliers { supplier-id: supplier-id })
    supplier
    (let ((new-total-deliveries (+ (get total-deliveries supplier) u1))
          (new-on-time-deliveries (+ (get on-time-deliveries supplier) (if on-time u1 u0)))
          (current-quality (get quality-score supplier))
          (new-quality-score (/ (+ (* current-quality (get total-deliveries supplier)) quality-score) new-total-deliveries))
          (compliance-score (default-to u10000 (get compliance-score (map-get? supplier-compliance { supplier-id: supplier-id }))))
          (new-rating (calculate-supplier-rating new-total-deliveries new-on-time-deliveries new-quality-score compliance-score)))
      
      (map-set suppliers
        { supplier-id: supplier-id }
        (merge supplier {
          total-deliveries: new-total-deliveries,
          on-time-deliveries: new-on-time-deliveries,
          quality-score: new-quality-score,
          overall-rating: new-rating,
          last-updated: block-height
        }))
      (ok true))
    (ok false)))

;; Public Functions

;; Register a new supplier
(define-public (register-supplier 
  (supplier-name (string-ascii 100))
  (contact-info (string-ascii 200)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? supplier-name-to-id { supplier-name: supplier-name })) ERR-SUPPLIER-EXISTS)
    
    (let ((new-supplier-id (+ (var-get supplier-id-counter) u1)))
      (var-set supplier-id-counter new-supplier-id)
      
      (map-set suppliers
        { supplier-id: new-supplier-id }
        {
          supplier-name: supplier-name,
          contact-info: contact-info,
          overall-rating: u10000,
          total-deliveries: u0,
          on-time-deliveries: u0,
          quality-score: u10000,
          certification-status: "pending",
          registered-by: tx-sender,
          registration-date: block-height,
          last-updated: block-height,
          status: "active"
        })
      
      (map-set supplier-name-to-id
        { supplier-name: supplier-name }
        { supplier-id: new-supplier-id })
      
      ;; Initialize compliance tracking
      (map-set supplier-compliance
        { supplier-id: new-supplier-id }
        {
          regulatory-compliance: false,
          safety-compliance: false,
          quality-compliance: false,
          environmental-compliance: false,
          last-audit-date: u0,
          next-audit-date: (+ block-height u26280), ;; ~6 months from now
          compliance-score: u0,
          violations-count: u0
        })
      
      (var-set total-suppliers (+ (var-get total-suppliers) u1))
      (ok new-supplier-id))))

;; Record material delivery and quality assessment
(define-public (record-material-delivery
  (delivery-id (string-ascii 50))
  (supplier-id uint)
  (material-type (string-ascii 50))
  (quantity-delivered uint)
  (quality-score uint)
  (defect-rate uint)
  (on-time bool)
  (batch-number (string-ascii 50))
  (inspection-notes (string-ascii 300)))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) 
                  (default-to false (get authorized (map-get? authorized-managers { manager: tx-sender })))) 
              ERR-UNAUTHORIZED)
    (asserts! (and (>= quality-score MIN-QUALITY) (<= quality-score MAX-QUALITY)) ERR-INVALID-QUALITY)
    (asserts! (is-some (map-get? suppliers { supplier-id: supplier-id })) ERR-SUPPLIER-NOT-FOUND)
    
    (let ((passed-inspection (meets-quality-standards material-type quality-score defect-rate)))
      
      (map-set material-deliveries
        { delivery-id: delivery-id }
        {
          supplier-id: supplier-id,
          material-type: material-type,
          quantity-delivered: quantity-delivered,
          quality-score: quality-score,
          defect-rate: defect-rate,
          delivery-date: block-height,
          on-time: on-time,
          inspector: tx-sender,
          inspection-notes: inspection-notes,
          batch-number: batch-number,
          passed-inspection: passed-inspection
        })
      
      ;; Update supplier performance metrics
      (unwrap-panic (update-supplier-performance supplier-id on-time quality-score))
      
      (var-set total-material-deliveries (+ (var-get total-material-deliveries) u1))
      (ok passed-inspection))))

;; Add supplier certification
(define-public (add-supplier-certification
  (supplier-id uint)
  (certification-type (string-ascii 50))
  (certification-body (string-ascii 100))
  (certificate-number (string-ascii 100))
  (validity-period uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-some (map-get? suppliers { supplier-id: supplier-id })) ERR-SUPPLIER-NOT-FOUND)
    
    (let ((new-cert-id (+ (var-get certification-counter) u1))
          (expiry-date (+ block-height validity-period)))
      
      (var-set certification-counter new-cert-id)
      
      (map-set supplier-certifications
        { certification-id: new-cert-id }
        {
          supplier-id: supplier-id,
          certification-type: certification-type,
          certification-body: certification-body,
          issue-date: block-height,
          expiry-date: expiry-date,
          certificate-number: certificate-number,
          verified-by: tx-sender,
          status: "active"
        })
      
      ;; Update supplier certification status
      (match (map-get? suppliers { supplier-id: supplier-id })
        supplier
        (map-set suppliers
          { supplier-id: supplier-id }
          (merge supplier { 
            certification-status: "certified",
            last-updated: block-height 
          }))
        false)
      
      (var-set total-certifications (+ (var-get total-certifications) u1))
      (ok new-cert-id))))

;; Update supplier compliance status
(define-public (update-supplier-compliance
  (supplier-id uint)
  (regulatory bool)
  (safety bool)
  (quality bool)
  (environmental bool)
  (violations-count uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-some (map-get? suppliers { supplier-id: supplier-id })) ERR-SUPPLIER-NOT-FOUND)
    
    (let ((compliance-score (+ (if regulatory u2500 u0)
                              (if safety u2500 u0)
                              (if quality u2500 u0)
                              (if environmental u2500 u0))))
      
      (map-set supplier-compliance
        { supplier-id: supplier-id }
        {
          regulatory-compliance: regulatory,
          safety-compliance: safety,
          quality-compliance: quality,
          environmental-compliance: environmental,
          last-audit-date: block-height,
          next-audit-date: (+ block-height u26280),
          compliance-score: compliance-score,
          violations-count: violations-count
        })
      
      ;; Update overall supplier rating
      (match (map-get? suppliers { supplier-id: supplier-id })
        supplier
        (let ((new-rating (calculate-supplier-rating 
                           (get total-deliveries supplier)
                           (get on-time-deliveries supplier)
                           (get quality-score supplier)
                           compliance-score)))
          (map-set suppliers
            { supplier-id: supplier-id }
            (merge supplier { 
              overall-rating: new-rating,
              last-updated: block-height
            })))
        false)
      
      (ok true))))

;; Set material quality standards
(define-public (set-material-standards
  (material-type (string-ascii 50))
  (minimum-quality uint)
  (maximum-defect-rate uint)
  (required-certs (list 5 (string-ascii 50))))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (and (>= minimum-quality MIN-QUALITY) (<= minimum-quality MAX-QUALITY)) ERR-INVALID-QUALITY)
    
    (map-set material-standards
      { material-type: material-type }
      {
        minimum-quality-score: minimum-quality,
        maximum-defect-rate: maximum-defect-rate,
        required-certifications: required-certs,
        created-by: tx-sender,
        created-at: block-height
      })
    
    (ok true)))

;; Authorize supplier manager
(define-public (authorize-manager (manager principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set authorized-managers
      { manager: manager }
      { authorized: true, authorized-by: tx-sender })
    (ok true)))

;; Update supplier rating manually (for exceptional cases)
(define-public (update-supplier-rating (supplier-id uint) (new-rating uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (and (>= new-rating MIN-RATING) (<= new-rating MAX-RATING)) ERR-INVALID-RATING)
    
    (match (map-get? suppliers { supplier-id: supplier-id })
      supplier
      (begin
        (map-set suppliers
          { supplier-id: supplier-id }
          (merge supplier { 
            overall-rating: new-rating,
            last-updated: block-height
          }))
        (ok true))
      ERR-SUPPLIER-NOT-FOUND)))

;; Read-only functions

;; Get supplier information by ID
(define-read-only (get-supplier (supplier-id uint))
  (map-get? suppliers { supplier-id: supplier-id }))

;; Get supplier ID by name
(define-read-only (get-supplier-id (supplier-name (string-ascii 100)))
  (map-get? supplier-name-to-id { supplier-name: supplier-name }))

;; Get material delivery information
(define-read-only (get-material-delivery (delivery-id (string-ascii 50)))
  (map-get? material-deliveries { delivery-id: delivery-id }))

;; Get supplier certification
(define-read-only (get-supplier-certification (certification-id uint))
  (map-get? supplier-certifications { certification-id: certification-id }))

;; Get supplier compliance status
(define-read-only (get-supplier-compliance (supplier-id uint))
  (map-get? supplier-compliance { supplier-id: supplier-id }))

;; Get material quality standards
(define-read-only (get-material-standards (material-type (string-ascii 50)))
  (map-get? material-standards { material-type: material-type }))

;; Get global supplier statistics
(define-read-only (get-supplier-stats)
  {
    total-suppliers: (var-get total-suppliers),
    total-deliveries: (var-get total-material-deliveries),
    total-certifications: (var-get total-certifications),
    current-supplier-count: (var-get supplier-id-counter)
  })

;; Check if manager is authorized
(define-read-only (is-authorized-manager (manager principal))
  (default-to false (get authorized (map-get? authorized-managers { manager: manager }))))

;; Generate supplier performance report
(define-read-only (get-supplier-performance-report (supplier-id uint))
  (match (map-get? suppliers { supplier-id: supplier-id })
    supplier
    (let ((compliance (map-get? supplier-compliance { supplier-id: supplier-id })))
      (some {
        supplier-info: supplier,
        compliance-status: compliance,
        performance-metrics: {
          on-time-percentage: (if (> (get total-deliveries supplier) u0)
                               (/ (* (get on-time-deliveries supplier) u10000) (get total-deliveries supplier))
                               u0),
          quality-rating: (get quality-score supplier),
          overall-rating: (get overall-rating supplier)
        }
      }))
    none))
