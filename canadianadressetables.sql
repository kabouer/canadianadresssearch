CREATE DATABASE IF NOT EXISTS canadian_addresses
CHARACTER SET utf8mb4
COLLATE utf8mb4_unicode_ci;

USE canadian_addresses;

-- ============================================
-- MUNICIPALITY
-- ============================================

CREATE TABLE municipality (
    municipality_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,

    name VARCHAR(150) NOT NULL,
    province CHAR(2) NOT NULL,

    INDEX idx_municipality_name (name),
    INDEX idx_municipality_province (province),

    CONSTRAINT chk_province CHECK (
        province IN (
            'AB', 'BC', 'MB', 'NB', 'NL',
            'NS', 'NT', 'NU', 'ON', 'PE',
            'QC', 'SK', 'YT'
        )
    )
) ENGINE=InnoDB;


-- ============================================
-- STREET
-- ============================================

CREATE TABLE street (
    street_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,

    municipality_id BIGINT UNSIGNED NOT NULL,

    generic VARCHAR(50) NULL,
    specific_name VARCHAR(200) NOT NULL,
    orientation VARCHAR(20) NULL,
    particle VARCHAR(50) NULL,

    INDEX idx_street_name (specific_name),
    INDEX idx_street_municipality (municipality_id),

    CONSTRAINT fk_street_municipality
        FOREIGN KEY (municipality_id)
        REFERENCES municipality(municipality_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE

) ENGINE=InnoDB;


-- ============================================
-- ADDRESS
-- ============================================

CREATE TABLE address (
    address_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,

    street_id BIGINT UNSIGNED NOT NULL,

    civic_number VARCHAR(20) NOT NULL,
    unit_number VARCHAR(20) NULL,
    no_civic_suffix VARCHAR(10) NULL,
    postal_code CHAR(6) NULL,

    INDEX idx_address_street (street_id),
    INDEX idx_address_postal_code (postal_code),
    INDEX idx_address_civic_number (civic_number),

    CONSTRAINT fk_address_street
        FOREIGN KEY (street_id)
        REFERENCES street(street_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE

) ENGINE=InnoDB;
