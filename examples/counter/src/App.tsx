import { useMemo, useState } from 'react'
import { TapGestureRecognizer, Text, useColorScheme, View } from 'nitro-ui-renderer'

export function App() {
  const [count, setCount] = useState(0)
  const dark = useColorScheme() === 'dark'
  const color = dark ? 'white' : 'black'
  const [increment, reset] = useMemo(() => {
    const add = new TapGestureRecognizer()
    add.onTap = () => setCount(value => value + 1)
    const clear = new TapGestureRecognizer()
    clear.onTap = () => setCount(0)
    return [add, clear] as const
  }, [])

  return (
    <View style={{ background: dark ? 'black' : 'white' }}
      layout={{ flex: 1, alignItems: 'center', justifyContent: 'center' }}>
      <Text iosRenderer="label" color={color} fontSize={28}>Pocket Counter</Text>
      <Text iosRenderer="label" color={color} fontSize={72} layout={{ margin: 24 }}>{String(count)}</Text>
      <Text iosRenderer="label" color={color} fontSize={22} layout={{ padding: 16 }} gestureRecognizers={[increment]}>
        Somar +1
      </Text>
      <Text iosRenderer="label" color={color} fontSize={18} layout={{ padding: 16 }} gestureRecognizers={[reset]}>
        Zerar
      </Text>
    </View>
  )
}
