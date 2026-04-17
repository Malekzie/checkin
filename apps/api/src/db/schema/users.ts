import { pgTable, uuid, varchar, timestamp, pgEnum, check } from 'drizzle-orm/pg-core';
import { sql } from 'drizzle-orm';

export const department = pgEnum('department', ['ramp', 'bagroom', 'tow', 'dispatch']);
export const tier = pgEnum('tier', ['agent', 'lead', 'supervisor', 'dm']);

export const users = pgTable(
  'users',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    email: varchar('email', { length: 256 }).notNull().unique(),
    firstName: varchar('first_name', { length: 100 }).notNull(),
    lastName: varchar('last_name', { length: 100 }).notNull(),
    department: department('department').notNull(),
    tier: tier('tier').notNull(),
    seniorityDate: timestamp('seniority_date', { withTimezone: true }),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp('updated_at', { withTimezone: true }).notNull().defaultNow(),
  },
  (t) => [
    check(
      'dispatch_tier_check',
      sql`NOT (${t.department} = 'dispatch' AND ${t.tier} IN ('agent', 'lead'))`,
    ),
  ],
);

export type User = typeof users.$inferSelect;
export type NewUser = typeof users.$inferInsert;
