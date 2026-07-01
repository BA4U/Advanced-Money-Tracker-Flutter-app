const admin = require('firebase-admin');
const path = require('path');

const serviceAccount = path.resolve(__dirname, '..', 'advanced-money-tracker-firebase-adminsdk-fbsvc-8d27aadc2f.json');

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount),
});

const db = admin.firestore();

async function scanDeadData() {
  const results = {
    deadInvites: [],
    orphanInvites: [],
    deadWorkspaces: [],
  };

  // --- SCAN WORKSPACE INVITES ---
  console.log('\n=== Scanning workspace_invites ===\n');
  const invitesSnap = await db.collection('workspace_invites').get();
  console.log(`Total invites found: ${invitesSnap.size}`);

  // Track unique workspace IDs referenced by all invites
  const referencedWorkspaceIds = new Set();

  for (const doc of invitesSnap.docs) {
    const data = doc.data();
    const inviteInfo = {
      id: doc.id,
      workspaceId: data.workspaceId,
      email: data.email,
      status: data.status,
      createdAt: data.createdAt ? new Date(data.createdAt).toISOString() : 'N/A',
      invitedBy: data.invitedBy,
      workspaceName: data.workspaceName || 'N/A',
    };

    if (data.workspaceId) {
      referencedWorkspaceIds.add(data.workspaceId);
    }

    // Dead invite: status is not 'pending'
    if (data.status && data.status !== 'pending') {
      results.deadInvites.push(inviteInfo);
    }
  }

  // Check referenced workspaces to find orphan invites
  console.log(`\nChecking ${referencedWorkspaceIds.size} unique workspaces referenced by invites...`);
  const existingWorkspaceIds = new Set();
  const batchSize = 10;
  const wsIds = Array.from(referencedWorkspaceIds);
  for (let i = 0; i < wsIds.length; i += batchSize) {
    const batch = wsIds.slice(i, i + batchSize);
    const wsSnap = await db.getAll(
      ...batch.map(id => db.collection('workspaces').doc(id))
    );
    for (const ws of wsSnap) {
      if (ws.exists) {
        existingWorkspaceIds.add(ws.id);
      }
    }
  }

  // Find orphan invites (pending invites where workspace doesn't exist)
  for (const doc of invitesSnap.docs) {
    const data = doc.data();
    if (
      data.status === 'pending' &&
      data.workspaceId &&
      !existingWorkspaceIds.has(data.workspaceId)
    ) {
      results.orphanInvites.push({
        id: doc.id,
        workspaceId: data.workspaceId,
        email: data.email,
        status: data.status,
        createdAt: data.createdAt ? new Date(data.createdAt).toISOString() : 'N/A',
        workspaceName: data.workspaceName || 'N/A',
      });
    }
  }

  // --- SCAN WORKSPACES ---
  console.log('\n=== Scanning workspaces ===\n');
  const workspacesSnap = await db.collection('workspaces').get();
  console.log(`Total workspaces found: ${workspacesSnap.size}`);

  // Collect all unique ownerIds
  const ownerIds = new Set();
  for (const doc of workspacesSnap.docs) {
    const data = doc.data();
    if (data.ownerId) {
      ownerIds.add(data.ownerId);
    } else {
      results.deadWorkspaces.push({
        id: doc.id,
        name: data.name || 'Unnamed',
        issue: 'No ownerId field',
        members: data.members ? Object.keys(data.members).length : 0,
      });
    }
  }

  // Check which owner user docs exist
  console.log(`\nChecking ${ownerIds.size} unique owner user documents...`);
  const userIds = Array.from(ownerIds);
  const existingUserIds = new Set();
  for (let i = 0; i < userIds.length; i += batchSize) {
    const batch = userIds.slice(i, i + batchSize);
    const userSnap = await db.getAll(
      ...batch.map(id => db.collection('users').doc(id))
    );
    for (const usr of userSnap) {
      if (usr.exists) {
        existingUserIds.add(usr.id);
      }
    }
  }

  // Find workspace docs where owner user no longer exists (orphan workspaces)
  for (const doc of workspacesSnap.docs) {
    const data = doc.data();
    if (data.ownerId && !existingUserIds.has(data.ownerId)) {
      results.deadWorkspaces.push({
        id: doc.id,
        name: data.name || 'Unnamed',
        issue: `Owner user (${data.ownerId}) no longer exists`,
        members: data.members ? Object.keys(data.members).length : 0,
      });
    }
  }

  return results;
}

async function deleteInvites(inviteIds, label) {
  if (inviteIds.length === 0) return;
  console.log(`\nDeleting ${inviteIds.length} ${label}...`);
  const batch = db.batch();
  for (const id of inviteIds) {
    batch.delete(db.collection('workspace_invites').doc(id));
  }
  await batch.commit();
  console.log(`Deleted ${inviteIds.length} ${label}.`);
}

async function deleteWorkspaces(workspaceIds) {
  if (workspaceIds.length === 0) return;
  console.log(`\nDeleting ${workspaceIds.length} dead workspaces...`);
  const batch = db.batch();
  for (const id of workspaceIds) {
    batch.delete(db.collection('workspaces').doc(id));
  }
  await batch.commit();
  console.log(`Deleted ${workspaceIds.length} dead workspaces.`);
}

async function main() {
  console.log('Starting scan of dead data...\n');

  const results = await scanDeadData();

  console.log('\n========================================');
  console.log('           SCAN RESULTS');
  console.log('========================================\n');

  // Dead invites (accepted, cancelled, rejected)
  console.log(`1. Dead invites (status != pending): ${results.deadInvites.length}`);
  if (results.deadInvites.length > 0) {
    console.log('   Sample:');
    results.deadInvites.slice(0, 5).forEach(i => {
      console.log(`   - [${i.status}] ${i.email} -> workspace ${i.workspaceId} (${i.workspaceName})`);
    });
  }

  // Orphan invites (pending but workspace gone)
  console.log(`\n2. Orphan invites (pending + workspace missing): ${results.orphanInvites.length}`);
  if (results.orphanInvites.length > 0) {
    console.log('   Sample:');
    results.orphanInvites.slice(0, 5).forEach(i => {
      console.log(`   - [${i.status}] ${i.email} -> missing workspace ${i.workspaceId}`);
    });
  }

  // Dead workspaces
  console.log(`\n3. Dead workspaces (no owner / owner gone): ${results.deadWorkspaces.length}`);
  if (results.deadWorkspaces.length > 0) {
    console.log('   List:');
    results.deadWorkspaces.forEach(w => {
      console.log(`   - [${w.id}] "${w.name}" - ${w.issue} (${w.members} members)`);
    });
  }

  console.log('\n========================================\n');

  return results;
}

// If run directly (not imported)
if (require.main === module) {
  const mode = process.argv[2] || 'scan';

  if (mode === 'delete') {
    main()
      .then(async (results) => {
        const deadInviteIds = results.deadInvites.map(i => i.id);
        const orphanInviteIds = results.orphanInvites.map(i => i.id);
        const deadWorkspaceIds = results.deadWorkspaces.map(w => w.id);
        const totalDeadInvites = deadInviteIds.length + orphanInviteIds.length;

        console.log('\n--- DELETING ---');
        await deleteInvites(deadInviteIds, 'dead invites');
        await deleteInvites(orphanInviteIds, 'orphan invites');
        await deleteWorkspaces(deadWorkspaceIds);

        console.log(`\nCleanup complete! Removed ${totalDeadInvites} invites and ${deadWorkspaceIds.length} workspaces.`);
        process.exit(0);
      })
      .catch(err => {
        console.error('Error:', err);
        process.exit(1);
      });
  } else {
    main()
      .then((results) => {
        const totalDeadInvites = results.deadInvites.length + results.orphanInvites.length;
        const totalDeadWorkspaces = results.deadWorkspaces.length;
        console.log(`\nSummary: ${totalDeadInvites} dead/orphan invites, ${totalDeadWorkspaces} dead workspaces found.`);
        console.log(`Run with: node ${process.argv[1]} delete`);
        process.exit(0);
      })
      .catch(err => {
        console.error('Error:', err);
        process.exit(1);
      });
  }
}

module.exports = { main, scanDeadData, deleteInvites, deleteWorkspaces };
