export interface StatusSummary {
  bannerActive: boolean;
  bannerTitle: string;
  latestVersion: string;
  minSupportedVersion: string;
  maintenanceMode: boolean;
  contactsCount: number;
  calendarEventsCount?: number;
  calendarSemester?: string;
  messWeekOf: string;
  broadcastsSent: number;
}

export interface StatusResponse {
  ok: boolean;
  connected: boolean;
  needsSetup: boolean;
  projectId: string;
  authSource: string | null;
  serviceAccountExists: boolean;
  serviceAccountPath: string;
  error: string | null;
  versionNumber: string | null;
  updateTime: string | null;
  summary: StatusSummary | null;
}

export interface StatsResponse {
  ok: boolean;
  totalInstalls: number;
  dau: number;
  wau: number;
  androidCount: number;
  iosCount: number;
  activeDuos: number;
  linkedUsers: number;
  activePairCodes: number;
  expiredPairCodes: number;
  openFeedbackCount: number;
  versionBreakdown: Array<{ version: string; count: number }>;
  versionSampleSize: number;
  checkedAt: string;
}

export interface CuimsHealthResponse {
  ok: boolean;
  statusCode: number;
  latencyMs: number;
  checkedAt: string;
  error?: string;
}

export interface CrashIssue {
  name?: string;
  title?: string;
  subtitle?: string;
  state?: string;
  eventCount?: string | number;
  affectedUsersCount?: string | number;
}

export interface CrashesResponse {
  ok: boolean;
  available: boolean;
  statusCode?: number;
  reason?: string;
  detail?: string;
  issues: CrashIssue[];
  consoleUrl: string;
}

export interface FeedbackItem {
  id: string;
  category: 'bug' | 'mess' | 'feature' | 'other' | string;
  message: string;
  platform: 'android' | 'ios' | string;
  appVersion: string;
  status: 'open' | 'resolved';
  createdAt: string;
}

export interface BuildArtifact {
  label: string;
  platform: 'android' | 'ios';
  relPath: string;
  exists: boolean;
  sizeBytes: number;
  updatedAt: string | null;
  sha256: string | null;
}

export interface BuildsResponse {
  ok: boolean;
  android: BuildArtifact;
  ios: BuildArtifact;
}

export interface SyncRepoResult {
  file: string;
  key: string;
  synced: boolean;
  parity?: boolean;
  sha256?: string;
  error?: string;
}

export interface HomeBannerConfig {
  id: string;
  title: string;
  body: string;
  route: string;
  tone: 'info' | 'warning' | 'urgent' | 'success';
  dismissible: boolean;
}

export interface AppUpdateConfig {
  latestVersion: string;
  minSupportedVersion: string;
  updateUrl: string;
  notes: string;
}

export interface FeatureFlagsConfig {
  maintenanceMode: boolean;
  adsEnabled?: boolean;
  duoEnabled?: boolean;
  wrappedEnabled?: boolean;
}

export type MealValue = string | { boys: string; girls: string };

export interface MealTiming {
  start: string;
  end: string;
}

export interface DayMenu {
  breakfast: MealValue;
  lunch: MealValue;
  snacks: MealValue;
  dinner: MealValue;
}

export interface WeeklyMessMenu {
  version: number;
  weekOf: string;
  updatedAt?: string;
  notice?: string;
  timings: Record<string, MealTiming>;
  weekendTimings?: Record<string, MealTiming>;
  days: Record<string, DayMenu>;
}

export interface CampusContact {
  id: string;
  title: string;
  shortLabel?: string;
  category: string;
  phones: string[];
  emails: string[];
  location?: string;
  hours?: string;
  notes?: string;
  tags?: string[];
}

export interface CampusContactsDoc {
  schemaVersion: number;
  lastVerified: string;
  helplineIvr: Array<{ digit: string; label: string }>;
  infoDesks: Array<{ desk: string; coverage: string }>;
  contacts: CampusContact[];
}

export type AcademicCalendarEventType =
  | 'holiday'
  | 'exam'
  | 'working_saturday'
  | 'event';

export interface AcademicCalendarEvent {
  id: string;
  date: string;
  endDate?: string;
  title: string;
  type: AcademicCalendarEventType;
  followsWeekday?: number;
}

export interface AcademicCalendarDoc {
  semester: string;
  session: string;
  updatedAt: string;
  events: AcademicCalendarEvent[];
}

export interface RemoteConfigValues {
  mess_menu_json: WeeklyMessMenu;
  campus_contacts_json: CampusContactsDoc;
  academic_calendar_json: AcademicCalendarDoc;
  home_banner_json: HomeBannerConfig;
  app_update_json: AppUpdateConfig;
  feature_flags_json: FeatureFlagsConfig;
}

export interface RemoteConfigResponse {
  ok: boolean;
  etag: string;
  versionNumber: string | null;
  updateTime: string | null;
  values: RemoteConfigValues;
}

export interface RemoteConfigVersion {
  versionNumber: string;
  updateTime: string;
  updateOrigin?: string;
  updateType?: string;
  description?: string;
}

export interface BroadcastEntry {
  id: string;
  messageId?: string;
  topic: string;
  title: string;
  body: string;
  route: string;
  sentAt: string;
}

export type NavSection =
  | 'overview'
  | 'crashes'
  | 'feedback'
  | 'banner_flags'
  | 'mess'
  | 'contacts'
  | 'calendar'
  | 'versions'
  | 'broadcasts'
  | 'builds';

export const ALLOWLISTED_ROUTES = [
  { value: '', label: 'None (open app)' },
  { value: '/notices', label: '/notices — Notices' },
  { value: '/academics', label: '/academics — Academics' },
  { value: '/academics?tab=marks', label: '/academics?tab=marks — Marks' },
  { value: '/academics?tab=results', label: '/academics?tab=results — Results' },
  { value: '/datesheet', label: '/datesheet — Exam Date Sheet' },
  { value: '/calendar', label: '/calendar — Academic Calendar' },
  { value: '/contacts', label: '/contacts — Campus Contacts' },
  { value: '/attendance', label: '/attendance — Attendance' },
  { value: '/timetable', label: '/timetable — Timetable' },
  { value: '/fees', label: '/fees — Fees' },
  { value: '/home', label: '/home — Home' },
];
