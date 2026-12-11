-- Moi service mot schema va mot user rieng, chi co quyen tren schema cua minh.
-- __SVC_PASS__ duoc setup-v2.sh thay bang mat khau sinh ngau nhien.
CREATE DATABASE IF NOT EXISTS account_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS course_db  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS enroll_db  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE USER IF NOT EXISTS 'account_svc'@'%'    IDENTIFIED BY '__SVC_PASS__';
CREATE USER IF NOT EXISTS 'course_svc'@'%'     IDENTIFIED BY '__SVC_PASS__';
CREATE USER IF NOT EXISTS 'enrollment_svc'@'%' IDENTIFIED BY '__SVC_PASS__';
GRANT SELECT, INSERT, UPDATE, DELETE ON account_db.* TO 'account_svc'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON course_db.*  TO 'course_svc'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON enroll_db.*  TO 'enrollment_svc'@'%';

CREATE TABLE IF NOT EXISTS account_db.Accounts (
  id INT AUTO_INCREMENT PRIMARY KEY,
  email VARCHAR(255) NOT NULL UNIQUE,
  fullName VARCHAR(100) NOT NULL,
  password VARCHAR(255) NOT NULL,
  createAt TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updateAt TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS course_db.Courses (
  id INT AUTO_INCREMENT PRIMARY KEY,
  title VARCHAR(200) NOT NULL,
  description TEXT NOT NULL,
  instructorId INT NOT NULL,
  createAt TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updateAt TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  KEY idx_instructor (instructorId)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS enroll_db.Enrollments (
  id INT AUTO_INCREMENT PRIMARY KEY,
  accountId INT NOT NULL,
  courseId INT NOT NULL,
  createAt TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_account_course (accountId, courseId)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
