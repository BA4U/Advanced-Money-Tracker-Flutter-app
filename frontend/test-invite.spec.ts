import { test, expect } from '@playwright/test';

// Increase timeout for Firebase and dev server
test.setTimeout(120000);

test('End-to-end workspace invitation flow', async ({ browser }) => {
  const inviterContext = await browser.newContext();
  const inviteeContext = await browser.newContext();

  const inviterPage = await inviterContext.newPage();
  const inviteePage = await inviteeContext.newPage();

  // Pipe ALL console messages
  inviterPage.on('console', msg => {
    console.log(`[Inviter Browser ${msg.type()}] ${msg.text()}`);
  });

  inviteePage.on('console', msg => {
    console.log(`[Invitee Browser ${msg.type()}] ${msg.text()}`);
  });

  const timestamp = Date.now();
  const inviterEmail = `inviter_${timestamp}@test.com`;
  const inviteeEmail = `invitee_${timestamp}@test.com`;
  const password = 'password123';

  console.log(`[Test] Inviter: ${inviterEmail}, Invitee: ${inviteeEmail}`);

  try {
    // --- STEP 1: Inviter Sign Up ---
    console.log('[Test] Phase 1: Inviter Signup');
    await inviterPage.goto('/signup');
    await inviterPage.fill('input[type="email"]', inviterEmail);
    const pwInputs = inviterPage.locator('input[type="password"]');
    await pwInputs.nth(0).fill(password);
    await pwInputs.nth(1).fill(password);
    await inviterPage.click('button:has-text("Sign Up")');

    await inviterPage.waitForURL('**/', { timeout: 30000 });
    await expect(inviterPage.locator('h1:has-text("Good morning")')).toBeVisible({ timeout: 15000 });
    console.log('[Test] Inviter signup successful');

    // Wait for workspace initialization
    console.log('[Test] Stabilizing for 5 seconds...');
    await inviterPage.waitForTimeout(5000);

    // --- STEP 2: Inviter Sends Invitation ---
    console.log('[Test] Phase 2: Send Invitation');
    await inviterPage.getByRole('link', { name: 'Settings' }).click();
    await inviterPage.waitForURL('**/settings', { timeout: 15000 });
    
    // Use a more robust selector for the tab
    console.log('[Test] Clicking Workspace tab');
    const workspaceTab = inviterPage.locator('button.settings-tab').filter({ hasText: 'Workspace' });
    await workspaceTab.waitFor({ state: 'visible' });
    await workspaceTab.click();
    
    // Verify it's active
    await expect(workspaceTab).toHaveClass(/active/, { timeout: 5000 });
    console.log('[Test] Navigated to Workspace settings tab');

    console.log('[Test] Waiting for Invite Team Member button...');
    const inviteBtn = inviterPage.getByRole('button', { name: 'Invite Team Member' });
    await expect(inviteBtn).toBeVisible({ timeout: 30000 });
    console.log('[Test] Invite Team Member button is visible');
    await inviteBtn.click();

    // Fill invitation modal
    console.log('[Test] Filling invitation modal');
    const emailInput = inviterPage.getByPlaceholder('name@example.com');
    await emailInput.waitFor({ state: 'visible' });
    await emailInput.fill(inviteeEmail);
    
    const editorRoleBtn = inviterPage.getByRole('button', { name: 'Editor' });
    await editorRoleBtn.click();
    
    await inviterPage.getByRole('button', { name: 'Send Invite' }).click();

    // Check for success toast
    console.log('[Test] Waiting for success toast');
    const toast = inviterPage.locator('.toast-success').or(inviterPage.locator('.toast:has-text("sent")'));
    await expect(toast).toBeVisible({ timeout: 20000 });
    console.log('[Test] Invitation sent successfully');

    // --- STEP 3: Invitee Sign Up ---
    console.log('[Test] Phase 3: Invitee Signup');
    await inviteePage.goto('/signup');
    await inviteePage.fill('input[type="email"]', inviteeEmail);
    const inviteePw = inviteePage.locator('input[type="password"]');
    await inviteePw.nth(0).fill(password);
    await inviteePw.nth(1).fill(password);
    await inviteePage.click('button:has-text("Sign Up")');

    await inviteePage.waitForURL('**/', { timeout: 30000 });
    await expect(inviteePage.locator('h1:has-text("Good morning")')).toBeVisible();
    await inviteePage.waitForTimeout(5000);
    console.log('[Test] Invitee signup successful');

    // --- STEP 4: Invitee Accepts Invitation ---
    console.log('[Test] Phase 4: Accept Invitation');
    await inviteePage.getByRole('link', { name: 'Settings' }).click();
    await inviteePage.locator('button.settings-tab').filter({ hasText: 'Workspace' }).click();

    // Wait for invitations to load
    console.log('[Test] Waiting for Join button to appear...');
    const joinBtn = inviteePage.getByRole('button', { name: 'Join Workspace' });
    await joinBtn.waitFor({ state: 'visible', timeout: 30000 });
    await joinBtn.click();

    // Verify success
    const inviteeToast = inviteePage.locator('.toast:has-text("joined")');
    await expect(inviteeToast).toBeVisible({ timeout: 15000 });
    console.log('[Test] Invitee successfully joined workspace');

  } catch (error) {
    console.error('[Test] FAIL DETECTED');
    await inviterPage.screenshot({ path: 'inviter-fail.png' });
    await inviteePage.screenshot({ path: 'invitee-fail.png' });
    throw error;
  } finally {
    await inviterContext.close();
    await inviteeContext.close();
  }
});
