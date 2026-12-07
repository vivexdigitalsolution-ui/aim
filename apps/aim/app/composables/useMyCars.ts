// The dealer's own cars with shipment, documents and port photos (database update 96). Empty before that file is run.
export function useMyCars() {
  const db = useDb()
  const cars = useState<any[]>('my-cars', () => [])
  async function load() {
    const { data, error } = await db.rpc('my_cars')
    cars.value = !error && Array.isArray(data) ? data : []
  }
  return { cars, load }
}
