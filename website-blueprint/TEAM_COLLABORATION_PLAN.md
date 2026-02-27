# Team Collaboration Feature - Implementation Plan

## Overview
Allow users to invite family members, partners, or team members to collaborate on finances with role-based access control.

---

## User Roles

| Role | Permissions |
|------|-------------|
| **Admin (Owner)** | Full access - can invite/remove members, change roles, view/edit/delete all data, manage billing |
| **Editor** | Can view and edit transactions, goals, budgets, loans. Cannot invite/remove members or change roles |
| **Viewer** | Read-only access - can view all data but cannot edit anything |

---

## Database Schema Changes (Firebase Firestore)

### Collection: `teams`
```javascript
{
  teamId: string,
  ownerId: string,           // User ID of the owner
  createdAt: timestamp,
  name: string,              // "Family Finance" or similar
  members: {
    [userId]: {
      role: 'admin' | 'editor' | 'viewer',
      joinedAt: timestamp,
      invitedBy: string       // User ID who sent invite
    }
  },
  sharedData: {
    transactions: boolean,    // Share transactions?
    goals: boolean,          // Share goals?
    budgets: boolean,       // Share budgets?
    loans: boolean           // Share loans?
  }
}
```

### Collection: `teamInvites`
```javascript
{
  inviteId: string,
  teamId: string,
  email: string,             // Email of person being invited
  role: 'editor' | 'viewer',
  status: 'pending' | 'accepted' | 'rejected',
  invitedBy: string,
  createdAt: timestamp,
  expiresAt: timestamp       // Invite expires in 7 days
}
```

---

## UI Components Needed

### 1. Team Settings Page (`/settings/team`)
- List of current team members
- Role badges (Admin, Editor, Viewer)
- Remove member button
- Change role dropdown
- Invite new member button

### 2. Invite Modal
- Email input
- Role selector (Editor/Viewer)
- Permission checkboxes (what data to share)
- Send invite button

### 3. Navigation Updates
- Add "Team" in Settings sidebar (only visible to Admin)
- Team members see shared data from other members

### 4. Permission Guards
- Editors: Full CRUD on transactions, goals, budgets, loans
- Viewers: Read-only (disable all edit buttons, show "View Only" badge)
- Redirect unauthorized actions to appropriate error pages

---

## UI Design Mockup

### Team Settings Page Layout:
```
┌─────────────────────────────────────────┐
│ 👥 Team Management                      │
├─────────────────────────────────────────┤
│                                         │
│ 👤 John (You)           [Admin] 👑     │
│    john@email.com                      │
│                                         │
│ ─────────────────────────────────────── │
│                                         │
│ 👤 Spouse             [Editor] ✏️       │
│    spouse@email.com    [Change Role]    │
│    Joined Jan 2026      [Remove]        │
│                                         │
│ ─────────────────────────────────────── │
│                                         │
│ 👤 Accountant          [Viewer] 👁       │
│    acc@email.com        [Change Role]   │
│    Joined Feb 2026      [Remove]        │
│                                         │
│ ─────────────────────────────────────── │
│                                         │
│ [+ Invite Team Member]                  │
│                                         │
└─────────────────────────────────────────┘
```

### Invite Modal:
```
┌─────────────────────────────────────────┐
│ Invite Team Member                  ✕   │
├─────────────────────────────────────────┤
│                                         │
│ Email Address                           │
│ ┌─────────────────────────────────────┐ │
│ │ john@family.com                     │ │
│ └─────────────────────────────────────┘ │
│                                         │
│ Role                                    │
│ ┌─────────────────────────────────────┐ │
│ │ ○ Viewer - Can only view data       │ │
│ │ ○ Editor - Can view and edit       │ │
│ └─────────────────────────────────────┘ │
│                                         │
│ Share Data With This Member             │
│ ☑ Transactions                         │
│ ☑ Goals                                │
│ ☑ Budgets                              │
│ ☑ Loans                                │
│                                         │
│ ┌─────────────────────────────────────┐ │
│ │         Send Invite                 │ │
│ └─────────────────────────────────────┘ │
│                                         │
└─────────────────────────────────────────┘
```

---

## Implementation Steps

### Phase 1: UI Components (This PR)
- [ ] TeamSettings page
- [ ] InviteMemberModal
- [ ] MemberList component
- [ ] RoleBadge component

### Phase 2: Database Setup
- [ ] Create teams collection
- [ ] Create teamInvites collection  
- [ ] Set up Firestore security rules
- [ ] Create Cloud Functions for:
  - Sending invites
  - Accepting invites
  - Removing members
  - Changing roles

### Phase 3: Integration
- [ ] Update authentication to check team membership
- [ ] Add permission checks to all CRUD operations
- [ ] Filter data based on team sharing settings
- [ ] Show "Shared with you" badges on shared data

### Phase 4: Notifications
- [ ] Email notifications for invites
- [ ] In-app notifications for accept/reject
- [ ] Notification bell updates

---

## Acceptance Criteria

1. ✅ Admin can invite users via email
2. ✅ Invited users receive and can accept/decline invites
3. ✅ Role badges display correctly
4. ✅ Editors can edit all shared data
5. ✅ Viewers see read-only interface
6. ✅ Admins can remove members
7. ✅ Admins can change member roles
8. ✅ Team data is properly secured in Firestore

---

## File Structure

```
frontend/src/
├── components/
│   ├── TeamSettings/
│   │   ├── TeamSettings.tsx
│   │   ├── TeamSettings.css
│   │   ├── InviteModal.tsx
│   │   ├── InviteModal.css
│   │   ├── MemberList.tsx
│   │   └── RoleBadge.tsx
├── pages/
│   └── Settings.tsx (add Team section)
├── services/
│   └── team.ts (team-related Firebase functions)
└── types/
    └── team.ts (TypeScript interfaces)
```
