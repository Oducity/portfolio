async function sendAppreciationEmail(message) {
  await transporter.sendMail({
    from: process.env.CONTACT_FROM,
    to: message.email,
    subject: "Thank you for contacting my portfolio",
    text: `Hello ${message.name},

Thank you for reaching out through my portfolio website.

I have received your message and appreciate you taking
the time to contact me.

I will review your message and respond as soon as possible.

Best regards,
Portfolio Administrator`,
  });
}
