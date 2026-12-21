CREATE TABLE IF NOT EXISTS users (
 id INT PRIMARY KEY AUTO_INCREMENT, username VARCHAR(24) NOT NULL UNIQUE,
 nickname VARCHAR(20) NOT NULL, password VARCHAR(255) NOT NULL,
 created DOUBLE NOT NULL, seen DOUBLE NOT NULL DEFAULT 0
) ENGINE=InnoDB CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
CREATE TABLE IF NOT EXISTS sessions (
 token BINARY(64) PRIMARY KEY, user_id INT NOT NULL, expires DOUBLE NOT NULL,
 INDEX(expires), FOREIGN KEY(user_id) REFERENCES users(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS messages (
 id BIGINT PRIMARY KEY AUTO_INCREMENT, sender INT NOT NULL, recipient INT NOT NULL,
 body TEXT NOT NULL, created DOUBLE NOT NULL, client_id VARBINARY(80) NOT NULL,
 UNIQUE(sender,client_id), INDEX(sender,recipient,id), INDEX(recipient,sender,id),
 FOREIGN KEY(sender) REFERENCES users(id), FOREIGN KEY(recipient) REFERENCES users(id)
) ENGINE=InnoDB CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
CREATE TABLE IF NOT EXISTS chat_reads (
 user_id INT NOT NULL, peer_id INT NOT NULL, last_id BIGINT NOT NULL,
 PRIMARY KEY(user_id,peer_id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS rate_limits (
 bucket BINARY(64) PRIMARY KEY, hits INT NOT NULL, expires DOUBLE NOT NULL, INDEX(expires)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS cat_devices (
 user_id INT PRIMARY KEY, token BINARY(64) NOT NULL UNIQUE, expires DOUBLE NOT NULL,
 seen DOUBLE NOT NULL DEFAULT 0, enabled TINYINT NOT NULL DEFAULT 0,
 peer_id VARCHAR(64) NOT NULL DEFAULT '', name VARCHAR(40) NOT NULL DEFAULT '',
 door VARCHAR(12) NOT NULL DEFAULT 'closed', version INT NOT NULL DEFAULT 7,
 arena TINYINT NOT NULL DEFAULT 0, power INT, claw TINYINT NOT NULL DEFAULT 0,
 FOREIGN KEY(user_id) REFERENCES users(id), INDEX(expires)
) ENGINE=InnoDB CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
CREATE TABLE IF NOT EXISTS cat_friends (
 low_id INT NOT NULL, high_id INT NOT NULL, requester INT NOT NULL,
 status ENUM('pending','accepted') NOT NULL, created DOUBLE NOT NULL,
 PRIMARY KEY(low_id,high_id), FOREIGN KEY(low_id) REFERENCES users(id),
 FOREIGN KEY(high_id) REFERENCES users(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS cat_profiles (
 user_id INT PRIMARY KEY, visibility ENUM('private','public') NOT NULL,
 FOREIGN KEY(user_id) REFERENCES users(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS cat_links (
 id VARBINARY(64) PRIMARY KEY, a BINARY(64) NOT NULL, b BINARY(64) NOT NULL,
 created DOUBLE NOT NULL, closed TINYINT NOT NULL DEFAULT 0,
 INDEX(created), FOREIGN KEY(a) REFERENCES cat_devices(token) ON DELETE CASCADE,
 FOREIGN KEY(b) REFERENCES cat_devices(token) ON DELETE CASCADE
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS cat_events (
 id BIGINT PRIMARY KEY AUTO_INCREMENT, recipient BINARY(64) NOT NULL, sender BINARY(64) NOT NULL,
 link_id VARBINARY(64) NOT NULL, message MEDIUMTEXT, closing TINYINT NOT NULL, created DOUBLE NOT NULL,
 INDEX(recipient,id), INDEX(created), FOREIGN KEY(link_id) REFERENCES cat_links(id) ON DELETE CASCADE
) ENGINE=InnoDB CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
CREATE TABLE IF NOT EXISTS xj_locks (
 id INT PRIMARY KEY, cleaned DOUBLE NOT NULL DEFAULT 0
) ENGINE=InnoDB;
INSERT IGNORE INTO xj_locks(id) VALUES (1),(2);
CREATE TABLE IF NOT EXISTS battle_accounts (
 uid INT PRIMARY KEY, power INT NOT NULL DEFAULT 10, xp INT NOT NULL DEFAULT 0,
 stamina DOUBLE NOT NULL DEFAULT 100, updated DOUBLE NOT NULL, roam_until DOUBLE NOT NULL DEFAULT 0,
 style INT, card TEXT, token BINARY(64), ready TINYINT NOT NULL DEFAULT 0,
 source VARCHAR(24) NOT NULL DEFAULT 'new', imported DOUBLE, fish INT NOT NULL DEFAULT 5,
 fish_day INT NOT NULL DEFAULT 0, wins INT NOT NULL DEFAULT 0, losses INT NOT NULL DEFAULT 0,
 FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB CHARACTER SET utf8mb4;
INSERT IGNORE INTO battle_accounts(uid,power,updated,source,imported)
 SELECT user_id,power,UNIX_TIMESTAMP(),'legacy-unverified',UNIX_TIMESTAMP()
 FROM cat_devices WHERE power BETWEEN 1 AND 100;
CREATE TABLE IF NOT EXISTS battle_ledger (
 uid INT NOT NULL, kind VARCHAR(16) NOT NULL, ref VARBINARY(64) NOT NULL,
 day INT NOT NULL, ts DOUBLE NOT NULL, xp INT NOT NULL DEFAULT 0, fish INT NOT NULL DEFAULT 0,
 PRIMARY KEY(uid,kind,ref), INDEX(uid,day,kind), FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS battle_matches (
 id BINARY(32) PRIMARY KEY, a INT NOT NULL, b INT NOT NULL, pair_key VARBINARY(32) NOT NULL,
 phase VARCHAR(12) NOT NULL, deadline DOUBLE NOT NULL, accepted DOUBLE, day INT,
 header TEXT NOT NULL, report MEDIUMTEXT, settlement TEXT,
 INDEX(phase,deadline), INDEX(pair_key,accepted), INDEX(a,phase), INDEX(b,phase),
 FOREIGN KEY(a) REFERENCES users(id), FOREIGN KEY(b) REFERENCES users(id)
) ENGINE=InnoDB CHARACTER SET utf8mb4;
CREATE TABLE IF NOT EXISTS battle_seats (
 bout BINARY(32) NOT NULL, uid INT NOT NULL, side INT, stake INT NOT NULL DEFAULT 0,
 payout INT NOT NULL DEFAULT 0, PRIMARY KEY(bout,uid), INDEX(uid,bout),
 FOREIGN KEY(bout) REFERENCES battle_matches(id), FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS battle_pending (
 uid INT NOT NULL, kind VARCHAR(16) NOT NULL, ref VARBINARY(64) NOT NULL,
 bout BINARY(32) NOT NULL, ts DOUBLE NOT NULL,
 PRIMARY KEY(uid,kind,ref), INDEX(bout,ts), FOREIGN KEY(bout) REFERENCES battle_matches(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS battle_odds (
 version INT NOT NULL, lhs INT NOT NULL, rhs INT NOT NULL, gap INT NOT NULL, odds INT NOT NULL,
 PRIMARY KEY(version,lhs,rhs,gap)
) ENGINE=InnoDB;
INSERT IGNORE INTO xj_locks(id) VALUES (3);
CREATE TABLE IF NOT EXISTS battle_podium (
 uid INT PRIMARY KEY, wins INT NOT NULL DEFAULT 0, losses INT NOT NULL DEFAULT 0,
 alias_code CHAR(8) NOT NULL, INDEX(wins,losses,uid), FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS battle_bulletins (
 bout BINARY(32) PRIMARY KEY, winner INT NOT NULL, loser INT NOT NULL, ko TINYINT NOT NULL,
 reveal_at DOUBLE NOT NULL, published DOUBLE, champion INT, crowned TINYINT NOT NULL DEFAULT 0,
 INDEX(published,reveal_at), INDEX(reveal_at,bout), FOREIGN KEY(bout) REFERENCES battle_matches(id)
) ENGINE=InnoDB;
INSERT IGNORE INTO battle_podium(uid,wins,losses,alias_code)
 SELECT uid,wins,losses,LEFT(SHA2(UUID(),256),8) FROM battle_accounts WHERE wins+losses>0 AND NOT EXISTS (SELECT 1 FROM xj_locks WHERE id=4);
INSERT IGNORE INTO xj_locks(id) VALUES (4);
CREATE TABLE IF NOT EXISTS paw_wallets (
 uid INT PRIMARY KEY, balance INT UNSIGNED NOT NULL DEFAULT 0, stamps INT NOT NULL DEFAULT 0,
 opened TINYINT NOT NULL DEFAULT 0, day INT NOT NULL DEFAULT 0, earned INT NOT NULL DEFAULT 0,
 bought INT NOT NULL DEFAULT 0, actions TEXT NOT NULL, items TEXT NOT NULL,
 FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS paw_ledger (
 seq BIGINT AUTO_INCREMENT PRIMARY KEY, uid INT NOT NULL, ref VARBINARY(80) NOT NULL,
 kind VARCHAR(24) NOT NULL, item VARCHAR(64) NOT NULL, delta INT NOT NULL,
 balance INT NOT NULL, ts DOUBLE NOT NULL, UNIQUE(uid,ref), INDEX(uid,seq),
 FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB CHARACTER SET utf8mb4;
CREATE TABLE IF NOT EXISTS paw_bets (
 bout BINARY(32) NOT NULL, uid INT NOT NULL, day INT NOT NULL, pair_key VARBINARY(32) NOT NULL,
 bonus INT NOT NULL, award INT, PRIMARY KEY(bout,uid), UNIQUE(uid,day,pair_key),
 FOREIGN KEY(bout) REFERENCES battle_matches(id), FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB;
INSERT IGNORE INTO xj_locks(id) VALUES (5);
CREATE TABLE IF NOT EXISTS battle_bet_podium (
 uid INT PRIMARY KEY, profit BIGINT NOT NULL, alias_code CHAR(8) NOT NULL,
 INDEX(profit DESC,uid), FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB;
INSERT IGNORE INTO battle_bet_podium(uid,profit,alias_code)
 SELECT s.uid,SUM(s.payout-s.stake),LEFT(SHA2(UUID(),256),8)
 FROM battle_seats s JOIN battle_matches m ON m.id=s.bout
 LEFT JOIN battle_bulletins b ON b.bout=s.bout
 WHERE s.stake>0 AND m.phase='done' AND (b.bout IS NULL OR b.published IS NOT NULL)
 GROUP BY s.uid;
INSERT IGNORE INTO xj_locks(id) VALUES (6);

CREATE TABLE IF NOT EXISTS lottery_draws (
 day INT PRIMARY KEY, number CHAR(3) CHARACTER SET ascii NOT NULL, drawn DOUBLE NOT NULL
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS lottery_tickets (
 uid INT NOT NULL, day INT NOT NULL, number CHAR(3) CHARACTER SET ascii NOT NULL,
 request_id BINARY(32) NOT NULL, bought DOUBLE NOT NULL, hits TINYINT, prize TINYINT,
 settled DOUBLE, seen TINYINT NOT NULL DEFAULT 0,
 PRIMARY KEY(uid,day), UNIQUE(uid,request_id), INDEX(settled,day), INDEX(uid,seen,day),
 FOREIGN KEY(uid) REFERENCES battle_accounts(uid)
) ENGINE=InnoDB;
INSERT IGNORE INTO xj_locks(id) VALUES (7);

CREATE TABLE IF NOT EXISTS battle_weekly (
 week_start BIGINT NOT NULL, uid INT NOT NULL, wins INT NOT NULL DEFAULT 0, losses INT NOT NULL DEFAULT 0,
 PRIMARY KEY(week_start,uid), INDEX(week_start,wins DESC,losses,uid), FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS battle_medals (
 week_start BIGINT PRIMARY KEY, uid INT NOT NULL, wins INT NOT NULL, losses INT NOT NULL,
 INDEX(uid,week_start), FOREIGN KEY(uid) REFERENCES users(id)
) ENGINE=InnoDB;
-- Import only published bouts from the launch week. UTC+8 Monday is day -3 at the epoch.
SET @monday = FLOOR((UNIX_TIMESTAMP()+288000)/604800)*604800-288000;
INSERT IGNORE INTO battle_weekly(week_start,uid,wins,losses)
 SELECT @monday,uid,SUM(w),SUM(1-w) FROM (
  SELECT winner AS uid,1 AS w FROM battle_bulletins WHERE published IS NOT NULL AND reveal_at>=@monday AND reveal_at<@monday+604800
  UNION ALL
  SELECT loser,0 FROM battle_bulletins WHERE published IS NOT NULL AND reveal_at>=@monday AND reveal_at<@monday+604800
 ) games WHERE NOT EXISTS (SELECT 1 FROM xj_locks WHERE id=8) GROUP BY uid;
INSERT IGNORE INTO xj_locks(id) VALUES (8);

-- Short-lived visit state. Logout and relay cleanup cascade from cat_links.
CREATE TABLE IF NOT EXISTS cat_visit_state (
 link_id VARBINARY(64) PRIMARY KEY, host INT NOT NULL, phase VARCHAR(12) NOT NULL,
 until_ts DOUBLE NOT NULL DEFAULT 0, last_hit DOUBLE NOT NULL DEFAULT 0,
 FOREIGN KEY(link_id) REFERENCES cat_links(id) ON DELETE CASCADE
) ENGINE=InnoDB;
INSERT IGNORE INTO xj_locks(id) VALUES (9);
