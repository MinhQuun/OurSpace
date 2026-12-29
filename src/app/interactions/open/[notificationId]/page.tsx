import NotificationOpen from "@/modules/couple-interaction/features/hub/notification-open";

export default async function InteractionNotificationOpenPage({
  params,
}: {
  params: Promise<{ notificationId: string }>;
}) {
  const { notificationId } = await params;
  return <NotificationOpen notificationId={notificationId} />;
}
