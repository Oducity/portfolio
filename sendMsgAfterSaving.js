const message = result.rows[0];

const [adminResult, visitorResult] = await Promise.allSettled([
  sendAdminNotification(message),
  sendAppreciationEmail(message),
]);

await pool.query(
  `UPDATE messages
     SET emailed = $1,
         appreciation_emailed = $2
     WHERE id = $3`,
  [
    adminResult.status === "fulfilled",
    visitorResult.status === "fulfilled",
    message.id,
  ],
);
