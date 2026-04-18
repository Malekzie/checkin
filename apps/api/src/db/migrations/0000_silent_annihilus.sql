CREATE TYPE "public"."department" AS ENUM('ramp', 'bagroom', 'tow', 'dispatch');--> statement-breakpoint
CREATE TYPE "public"."tier" AS ENUM('agent', 'lead', 'supervisor', 'dm');--> statement-breakpoint
CREATE TABLE "users" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"email" varchar(256) NOT NULL,
	"first_name" varchar(100) NOT NULL,
	"last_name" varchar(100) NOT NULL,
	"department" "department" NOT NULL,
	"tier" "tier" NOT NULL,
	"seniority_date" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "users_email_unique" UNIQUE("email"),
	CONSTRAINT "dispatch_tier_check" CHECK (NOT ("users"."department" = 'dispatch' AND "users"."tier" IN ('agent', 'lead')))
);
