;; Permafrost Thaw Detection Contract
;; Temperature and ground stability sensors monitoring permafrost degradation and carbon release
;; Thaw depth tracking and carbon emission calculations with environmental impact assessment tools

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_MEASUREMENT (err u201))
(define-constant ERR_SENSOR_NOT_FOUND (err u202))
(define-constant ERR_INVALID_COORDINATES (err u203))
(define-constant ERR_THAW_THRESHOLD_EXCEEDED (err u204))
(define-constant ERR_INVALID_DEPTH (err u205))

;; Thresholds and limits
(define-constant CRITICAL_THAW_DEPTH u200) ;; 2 meters in centimeters
(define-constant FREEZING_TEMPERATURE 0) ;; 0 degrees Celsius in scaled units
(define-constant MAX_THAW_DEPTH u500) ;; Maximum trackable depth: 5 meters
(define-constant CARBON_EMISSION_FACTOR u15) ;; kg CO2 per cubic meter thawed
(define-constant MAX_LATITUDE 90000000) ;; 90 degrees * 1e6 for precision
(define-constant MIN_LATITUDE -90000000) ;; -90 degrees * 1e6 for precision
(define-constant MAX_LONGITUDE 180000000) ;; 180 degrees * 1e6 for precision
(define-constant MIN_LONGITUDE -180000000) ;; -180 degrees * 1e6 for precision

;; Data Variables
(define-data-var measurement-counter uint u0)
(define-data-var sensor-counter uint u0)
(define-data-var thaw-event-counter uint u0)
(define-data-var total-carbon-released uint u0)
(define-data-var contract-active bool true)

;; Data Maps
(define-map permafrost-sensors
    { sensor-id: uint }
    {
        operator: principal,
        sensor-type: (string-ascii 40),
        latitude: int,
        longitude: int,
        depth-range: uint,
        installation-date: uint,
        calibration-status: bool,
        active: bool
    }
)

(define-map temperature-measurements
    { measurement-id: uint }
    {
        sensor-id: uint,
        timestamp: uint,
        surface-temperature: int,
        subsurface-temperatures: (list 10 int),
        thaw-depth: uint,
        soil-moisture: uint,
        latitude: int,
        longitude: int,
        data-integrity-hash: (buff 32),
        validated: bool
    }
)

(define-map thaw-events
    { event-id: uint }
    {
        detection-timestamp: uint,
        latitude: int,
        longitude: int,
        thaw-depth: uint,
        affected-area: uint,
        estimated-carbon-release: uint,
        event-severity: uint,
        mitigation-required: bool,
        monitoring-status: (string-ascii 20)
    }
)

(define-map carbon-calculations
    { calculation-id: uint }
    {
        measurement-id: uint,
        thaw-volume: uint,
        carbon-released: uint,
        calculation-method: (string-ascii 30),
        confidence-level: uint,
        timestamp: uint
    }
)

(define-map authorized-researchers
    { researcher: principal }
    { 
        authorized: bool,
        specialization: (string-ascii 50),
        authorization-date: uint
    }
)

;; Private Functions
(define-private (is-valid-coordinates (lat int) (lon int))
    (and 
        (>= lat MIN_LATITUDE)
        (<= lat MAX_LATITUDE)
        (>= lon MIN_LONGITUDE)
        (<= lon MAX_LONGITUDE)
    )
)

(define-private (is-researcher-authorized (researcher principal))
    (default-to false (get authorized (map-get? authorized-researchers { researcher: researcher })))
)

(define-private (calculate-thaw-depth (temperatures (list 10 int)))
    (let (
        (depth-count (len temperatures))
        (thawed-layers (filter is-above-freezing temperatures))
    )
        (* (len thawed-layers) u20) ;; 20cm per measurement layer
    )
)

(define-private (is-above-freezing (temp int))
    (> temp FREEZING_TEMPERATURE)
)

(define-private (calculate-carbon-emission (thaw-depth uint) (area uint))
    (let (
        (thaw-volume (/ (* thaw-depth area) u10000)) ;; Convert to cubic meters
    )
        (* thaw-volume CARBON_EMISSION_FACTOR)
    )
)

(define-private (determine-severity (thaw-depth uint))
    (if (> thaw-depth (* CRITICAL_THAW_DEPTH u2))
        u10 ;; Critical
        (if (> thaw-depth CRITICAL_THAW_DEPTH)
            u7 ;; High
            (if (> thaw-depth (/ CRITICAL_THAW_DEPTH u2))
                u5 ;; Moderate
                u2 ;; Low
            )
        )
    )
)

(define-private (increment-measurement-counter)
    (let ((current-counter (var-get measurement-counter)))
        (var-set measurement-counter (+ current-counter u1))
        (+ current-counter u1)
    )
)

(define-private (increment-sensor-counter)
    (let ((current-counter (var-get sensor-counter)))
        (var-set sensor-counter (+ current-counter u1))
        (+ current-counter u1)
    )
)

(define-private (increment-event-counter)
    (let ((current-counter (var-get thaw-event-counter)))
        (var-set thaw-event-counter (+ current-counter u1))
        (+ current-counter u1)
    )
)

;; Public Functions

;; Register a permafrost monitoring sensor
(define-public (register-permafrost-sensor
    (sensor-type (string-ascii 40))
    (lat int)
    (lon int)
    (depth-range uint)
)
    (let (
        (new-sensor-id (increment-sensor-counter))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-valid-coordinates lat lon) ERR_INVALID_COORDINATES)
        (asserts! (and (> depth-range u0) (<= depth-range MAX_THAW_DEPTH)) ERR_INVALID_DEPTH)
        (asserts! (var-get contract-active) ERR_UNAUTHORIZED)
        
        (map-set permafrost-sensors
            { sensor-id: new-sensor-id }
            {
                operator: tx-sender,
                sensor-type: sensor-type,
                latitude: lat,
                longitude: lon,
                depth-range: depth-range,
                installation-date: burn-block-height,
                calibration-status: true,
                active: true
            }
        )
        (ok new-sensor-id)
    )
)

;; Submit temperature measurement data
(define-public (submit-temperature-data
    (sensor-id uint)
    (surface-temp int)
    (subsurface-temps (list 10 int))
    (soil-moisture uint)
    (lat int)
    (lon int)
    (data-hash (buff 32))
)
    (let (
        (measurement-id (increment-measurement-counter))
        (sensor (map-get? permafrost-sensors { sensor-id: sensor-id }))
        (calculated-thaw-depth (calculate-thaw-depth subsurface-temps))
    )
        (asserts! (is-some sensor) ERR_SENSOR_NOT_FOUND)
        (asserts! (is-valid-coordinates lat lon) ERR_INVALID_COORDINATES)
        (asserts! (is-researcher-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (var-get contract-active) ERR_UNAUTHORIZED)
        
        ;; Store temperature measurement
        (map-set temperature-measurements
            { measurement-id: measurement-id }
            {
                sensor-id: sensor-id,
                timestamp: burn-block-height,
                surface-temperature: surface-temp,
                subsurface-temperatures: subsurface-temps,
                thaw-depth: calculated-thaw-depth,
                soil-moisture: soil-moisture,
                latitude: lat,
                longitude: lon,
                data-integrity-hash: data-hash,
                validated: false
            }
        )
        
        ;; Check for critical thaw conditions
        (if (> calculated-thaw-depth CRITICAL_THAW_DEPTH)
            (begin
                (try! (create-thaw-event measurement-id calculated-thaw-depth lat lon))
                (ok measurement-id)
            )
            (ok measurement-id)
        )
    )
)

;; Create thaw event record
(define-public (create-thaw-event
    (measurement-id uint)
    (thaw-depth uint)
    (lat int)
    (lon int)
)
    (let (
        (event-id (increment-event-counter))
        (estimated-area u10000) ;; Default 1 hectare in square meters
        (carbon-release (calculate-carbon-emission thaw-depth estimated-area))
        (severity (determine-severity thaw-depth))
    )
        (asserts! (is-researcher-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (var-get contract-active) ERR_UNAUTHORIZED)
        
        ;; Update total carbon released
        (var-set total-carbon-released (+ (var-get total-carbon-released) carbon-release))
        
        (map-set thaw-events
            { event-id: event-id }
            {
                detection-timestamp: burn-block-height,
                latitude: lat,
                longitude: lon,
                thaw-depth: thaw-depth,
                affected-area: estimated-area,
                estimated-carbon-release: carbon-release,
                event-severity: severity,
                mitigation-required: (>= severity u7),
                monitoring-status: "ACTIVE"
            }
        )
        (ok event-id)
    )
)

;; Validate measurement data
(define-public (validate-measurement (measurement-id uint))
    (let (
        (measurement (map-get? temperature-measurements { measurement-id: measurement-id }))
    )
        (asserts! (is-some measurement) ERR_INVALID_MEASUREMENT)
        (asserts! (is-researcher-authorized tx-sender) ERR_UNAUTHORIZED)
        
        (map-set temperature-measurements
            { measurement-id: measurement-id }
            (merge (unwrap-panic measurement) { validated: true })
        )
        (ok true)
    )
)

;; Authorize researcher
(define-public (authorize-researcher 
    (researcher principal)
    (specialization (string-ascii 50))
)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (map-set authorized-researchers
            { researcher: researcher }
            {
                authorized: true,
                specialization: specialization,
                authorization-date: burn-block-height
            }
        )
        (ok true)
    )
)

;; Update sensor calibration
(define-public (update-sensor-calibration (sensor-id uint))
    (let (
        (sensor (map-get? permafrost-sensors { sensor-id: sensor-id }))
    )
        (asserts! (is-some sensor) ERR_SENSOR_NOT_FOUND)
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        
        (map-set permafrost-sensors
            { sensor-id: sensor-id }
            (merge (unwrap-panic sensor) { calibration-status: true })
        )
        (ok true)
    )
)

;; Read-only functions

;; Get sensor information
(define-read-only (get-sensor-info (sensor-id uint))
    (map-get? permafrost-sensors { sensor-id: sensor-id })
)

;; Get temperature measurement
(define-read-only (get-temperature-measurement (measurement-id uint))
    (map-get? temperature-measurements { measurement-id: measurement-id })
)

;; Get thaw event details
(define-read-only (get-thaw-event (event-id uint))
    (map-get? thaw-events { event-id: event-id })
)

;; Get carbon calculation
(define-read-only (get-carbon-calculation (calculation-id uint))
    (map-get? carbon-calculations { calculation-id: calculation-id })
)

;; Get total carbon released
(define-read-only (get-total-carbon-released)
    (var-get total-carbon-released)
)

;; Get measurement count
(define-read-only (get-measurement-count)
    (var-get measurement-counter)
)

;; Get sensor count
(define-read-only (get-sensor-count)
    (var-get sensor-counter)
)

;; Get thaw event count
(define-read-only (get-thaw-event-count)
    (var-get thaw-event-counter)
)

;; Check researcher authorization
(define-read-only (is-researcher-auth (researcher principal))
    (is-researcher-authorized researcher)
)

;; Contract management functions
(define-public (deactivate-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set contract-active false)
        (ok true)
    )
)

(define-public (activate-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set contract-active true)
        (ok true)
    )
)

