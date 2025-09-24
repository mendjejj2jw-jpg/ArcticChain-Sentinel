;; Ice Sheet Stability Monitoring Contract
;; Satellite and ground-based sensors tracking ice thickness, movement, and calving events in real-time
;; Data validation and storage for ice sheet metrics with alert system for critical stability changes

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_MEASUREMENT (err u101))
(define-constant ERR_MEASUREMENT_NOT_FOUND (err u102))
(define-constant ERR_SENSOR_NOT_REGISTERED (err u103))
(define-constant ERR_INVALID_COORDINATES (err u104))
(define-constant ERR_CRITICAL_THRESHOLD_BREACH (err u105))

;; Critical thresholds
(define-constant CRITICAL_THICKNESS_THRESHOLD u50) ;; meters
(define-constant CRITICAL_MOVEMENT_THRESHOLD u100) ;; centimeters per day
(define-constant MAX_LATITUDE 90000000) ;; 90 degrees * 1e6 for precision
(define-constant MIN_LATITUDE -90000000) ;; -90 degrees * 1e6 for precision
(define-constant MAX_LONGITUDE 180000000) ;; 180 degrees * 1e6 for precision
(define-constant MIN_LONGITUDE -180000000) ;; -180 degrees * 1e6 for precision

;; Data Variables
(define-data-var measurement-counter uint u0)
(define-data-var sensor-counter uint u0)
(define-data-var critical-alert-counter uint u0)
(define-data-var contract-paused bool false)

;; Data Maps
(define-map sensors
    { sensor-id: uint }
    {
        operator: principal,
        sensor-type: (string-ascii 50),
        latitude: int,
        longitude: int,
        installation-height: uint,
        active: bool,
        last-calibration: uint
    }
)

(define-map ice-measurements
    { measurement-id: uint }
    {
        sensor-id: uint,
        timestamp: uint,
        ice-thickness: uint,
        movement-rate: uint,
        temperature: int,
        pressure: uint,
        latitude: int,
        longitude: int,
        data-hash: (buff 32),
        verified: bool
    }
)

(define-map calving-events
    { event-id: uint }
    {
        detection-timestamp: uint,
        latitude: int,
        longitude: int,
        estimated-volume: uint,
        detection-method: (string-ascii 30),
        severity-level: uint,
        verified: bool
    }
)

(define-map critical-alerts
    { alert-id: uint }
    {
        alert-type: (string-ascii 50),
        measurement-id: uint,
        timestamp: uint,
        threshold-breached: uint,
        current-value: uint,
        severity: uint,
        acknowledged: bool
    }
)

(define-map authorized-operators
    { operator: principal }
    { authorized: bool }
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

(define-private (is-authorized (operator principal))
    (default-to false (get authorized (map-get? authorized-operators { operator: operator })))
)

(define-private (check-critical-thresholds (thickness uint) (movement uint))
    (or 
        (< thickness CRITICAL_THICKNESS_THRESHOLD)
        (> movement CRITICAL_MOVEMENT_THRESHOLD)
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

(define-private (increment-alert-counter)
    (let ((current-counter (var-get critical-alert-counter)))
        (var-set critical-alert-counter (+ current-counter u1))
        (+ current-counter u1)
    )
)

;; Public Functions

;; Register a new sensor
(define-public (register-sensor 
    (sensor-type (string-ascii 50))
    (lat int)
    (lon int)
    (installation-height uint)
)
    (let (
        (new-sensor-id (increment-sensor-counter))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-valid-coordinates lat lon) ERR_INVALID_COORDINATES)
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        
        (map-set sensors
            { sensor-id: new-sensor-id }
            {
                operator: tx-sender,
                sensor-type: sensor-type,
                latitude: lat,
                longitude: lon,
                installation-height: installation-height,
                active: true,
                last-calibration: burn-block-height
            }
        )
        (ok new-sensor-id)
    )
)

;; Submit ice measurement data
(define-public (submit-measurement
    (sensor-id uint)
    (thickness uint)
    (movement uint)
    (temperature int)
    (pressure uint)
    (lat int)
    (lon int)
    (data-hash (buff 32))
)
    (let (
        (measurement-id (increment-measurement-counter))
        (sensor (map-get? sensors { sensor-id: sensor-id }))
    )
        (asserts! (is-some sensor) ERR_SENSOR_NOT_REGISTERED)
        (asserts! (is-valid-coordinates lat lon) ERR_INVALID_COORDINATES)
        (asserts! (> thickness u0) ERR_INVALID_MEASUREMENT)
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        
        ;; Store measurement
        (map-set ice-measurements
            { measurement-id: measurement-id }
            {
                sensor-id: sensor-id,
                timestamp: burn-block-height,
                ice-thickness: thickness,
                movement-rate: movement,
                temperature: temperature,
                pressure: pressure,
                latitude: lat,
                longitude: lon,
                data-hash: data-hash,
                verified: false
            }
        )
        
        ;; Check for critical conditions
        (if (check-critical-thresholds thickness movement)
            (begin
                (try! (create-critical-alert "THRESHOLD_BREACH" measurement-id thickness movement))
                (ok measurement-id)
            )
            (ok measurement-id)
        )
    )
)

;; Create critical alert
(define-public (create-critical-alert
    (alert-type (string-ascii 50))
    (measurement-id uint)
    (threshold-value uint)
    (current-value uint)
)
    (let (
        (alert-id (increment-alert-counter))
    )
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        
        (map-set critical-alerts
            { alert-id: alert-id }
            {
                alert-type: alert-type,
                measurement-id: measurement-id,
                timestamp: burn-block-height,
                threshold-breached: threshold-value,
                current-value: current-value,
                severity: (if (< current-value (/ threshold-value u2)) u10 u5),
                acknowledged: false
            }
        )
        (ok alert-id)
    )
)

;; Verify measurement data
(define-public (verify-measurement (measurement-id uint))
    (let (
        (measurement (map-get? ice-measurements { measurement-id: measurement-id }))
    )
        (asserts! (is-some measurement) ERR_MEASUREMENT_NOT_FOUND)
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        
        (map-set ice-measurements
            { measurement-id: measurement-id }
            (merge (unwrap-panic measurement) { verified: true })
        )
        (ok true)
    )
)

;; Authorize operator
(define-public (authorize-operator (operator principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (map-set authorized-operators
            { operator: operator }
            { authorized: true }
        )
        (ok true)
    )
)

;; Deactivate sensor
(define-public (deactivate-sensor (sensor-id uint))
    (let (
        (sensor (map-get? sensors { sensor-id: sensor-id }))
    )
        (asserts! (is-some sensor) ERR_SENSOR_NOT_REGISTERED)
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        
        (map-set sensors
            { sensor-id: sensor-id }
            (merge (unwrap-panic sensor) { active: false })
        )
        (ok true)
    )
)

;; Read-only functions

;; Get sensor information
(define-read-only (get-sensor-info (sensor-id uint))
    (map-get? sensors { sensor-id: sensor-id })
)

;; Get measurement data
(define-read-only (get-measurement (measurement-id uint))
    (map-get? ice-measurements { measurement-id: measurement-id })
)

;; Get critical alert
(define-read-only (get-critical-alert (alert-id uint))
    (map-get? critical-alerts { alert-id: alert-id })
)

;; Get counters
(define-read-only (get-measurement-count)
    (var-get measurement-counter)
)

(define-read-only (get-sensor-count)
    (var-get sensor-counter)
)

(define-read-only (get-alert-count)
    (var-get critical-alert-counter)
)

;; Check if operator is authorized
(define-read-only (is-operator-authorized (operator principal))
    (is-authorized operator)
)

;; Emergency functions
(define-public (pause-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set contract-paused true)
        (ok true)
    )
)

(define-public (unpause-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set contract-paused false)
        (ok true)
    )
)

