# Social feed

Home reads the personal feed from GET /api/v1/feed. That response includes upload and text limits, cursor, ownership, engagement, and an author summary for the viewer's own or a public profile. Post details use GET /api/v1/posts/{post}. Gist Trail reads the comments endpoint and links to permitted author profiles. Laravel filters visibility and blocked accounts for feed content and media.

The composer submits text or multipart images to POST /api/v1/posts. Gallery and camera images are resized before upload, and the user can remove attachments before submitting. Visibility values are private, connections, and public. Private is the default. The composer displays progress and retains the draft on recoverable failures. Editing keeps existing images unless the user selects replacements.

The feed loads older posts as the user approaches the bottom, with a Load more fallback and a single request at a time. Refresh cancels old page loads. Like and unlike update only one card and restore the previous state on failure. Comments use server counts and the report routes use the existing safety taxonomy. Protected photos and post media use authenticated reads from the configured API origin.
