-- Adds Science as a class. SQLite can't change a CHECK constraint in place, so
-- the activities table is rebuilt with the new list and every row copied across.
-- No other table references activities, so dropping the old one is safe.
CREATE TABLE activities_new (
    id                 TEXT PRIMARY KEY NOT NULL,
    student_id         INTEGER NOT NULL REFERENCES students(id),
    teacher_id         INTEGER NOT NULL REFERENCES teachers(id),
    reward_description TEXT NOT NULL,
    star_diff          INTEGER NOT NULL,
    timestamp          TEXT NOT NULL,
    kind               TEXT NOT NULL CHECK (kind IN ('reward', 'take_away', 'cash_in')),
    subject            TEXT NOT NULL CHECK (subject IN (
        'art', 'ilp', 'maths', 'english', 'science', 'humanities', 'citizenship', 'vocational', 'options'
    ))
);

INSERT INTO activities_new
    (id, student_id, teacher_id, reward_description, star_diff, timestamp, kind, subject)
SELECT id, student_id, teacher_id, reward_description, star_diff, timestamp, kind, subject
FROM activities;

-- Also drops the old table's index
DROP TABLE activities;
ALTER TABLE activities_new RENAME TO activities;

CREATE INDEX activities_student_subject ON activities (student_id, subject);
