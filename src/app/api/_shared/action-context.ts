export function actionContext(action: string) {
  return { params: Promise.resolve({ action }) };
}
